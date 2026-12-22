#!/usr/bin/env python3
"""Shows the screen of an iPhone plugged in over USB in a window, view only.

The capture protocol comes from iphone-control. This file adds a USB reader that never lets the
phone wait, a GTK 4 window that displays the decoded frames straight from GPU memory and a repair for
a phone that stopped answering.
"""

import ctypes
import errno
import json
import os
import signal
import socket
import subprocess
import sys
import tempfile
import threading
import time

import gi

gi.require_version("Gdk", "4.0")
gi.require_version("Gsk", "4.0")
gi.require_version("Gst", "1.0")
gi.require_version("Gtk", "4.0")
from gi.repository import Gdk, Gio, GLib, Gsk, Gst, Gtk  # noqa: E402

from iphone_control import screencap, usbfs, valeria  # noqa: E402

APP_ID = "dev.nolight.IPhoneMirror"
H264 = "video/x-h264,stream-format=avc,alignment=au"
# The phone sends no B-frames but its stream does not say so. Without compliance=flexible the decoder
# holds 14 frames back to reorder them, which is 230 ms of lag.
PIPELINE = (
    f"appsrc name=src is-live=true format=time do-timestamp=true caps={H264} ! h264parse ! "
    "vah264dec name=dec compliance=flexible ! queue max-size-buffers=1 max-size-bytes=0 max-size-time=0 leaky=downstream ! "
    "gtk4paintablesink name=sink sync=false"
)
CSS = """
window { background: black; }
label { color: white; font-size: 14pt; }
"""

# A phone that is ready to stream says so within 0.1 s and sends a picture 0.2 s later. One that needs a
# USB reset first stays silent, and the longer defaults only delay the reset and the repair after it.
screencap.FIRST_MESSAGE_S = 1
screencap.FIRST_FRAME_S = 4
screencap.RETRY_S = 5
screencap.RESTARTS = 1

# The iOS daemon that serves the screen over USB.
SCREEN_DAEMON = "audiomxd"
# How long a phone that stayed silent after a repair is left alone. Every attempt resets its USB port, and
# a long series of resets can take down the hub with everything else on it.
GIVE_UP_S = 60


class Urb(ctypes.Structure):
    """struct usbdevfs_urb."""

    _fields_ = [
        ("type", ctypes.c_ubyte),
        ("endpoint", ctypes.c_ubyte),
        ("status", ctypes.c_int),
        ("flags", ctypes.c_uint),
        ("buffer", ctypes.c_void_p),
        ("buffer_length", ctypes.c_int),
        ("actual_length", ctypes.c_int),
        ("start_frame", ctypes.c_int),
        ("number_of_packets", ctypes.c_int),
        ("error_count", ctypes.c_int),
        ("signr", ctypes.c_uint),
        ("usercontext", ctypes.c_void_p),
    ]


class QueuedReads(usbfs.Handle):
    """A USB handle that keeps bulk reads queued in the kernel, so the phone can always send.

    The stock handle issues one 64 KiB read at a time. The phone waits between two of them, and on
    fragmented memory the kernel fails the allocation, which ends the whole session.
    """

    BULK = 3
    COUNT = 32
    SIZE = 16384
    SUBMIT = usbfs._ioc(2, 10, ctypes.sizeof(Urb))
    REAP = usbfs._ioc(1, 12, ctypes.sizeof(ctypes.c_void_p))
    RETRIES = 100
    # Whether the phone has sent anything since the last handle was opened.
    answered = False

    def __init__(self, node):
        super().__init__(node)
        QueuedReads.answered = False
        self.libc = ctypes.CDLL(None, use_errno=True)
        self.libc.ioctl.argtypes = [ctypes.c_int, ctypes.c_ulong, ctypes.c_void_p]
        self.urbs = {}

    def _submit(self, urb):
        """Queue one read. The kernel keeps the address of urb, so it has to stay in self.urbs."""
        for _ in range(self.RETRIES):
            if self.libc.ioctl(self.fd, self.SUBMIT, ctypes.byref(urb)) == 0:
                return
            if ctypes.get_errno() != errno.ENOMEM:
                break
            time.sleep(0.002)
        code = ctypes.get_errno()
        raise usbfs.UsbError(code, os.strerror(code))

    def bulk_read(self, ep, buf, timeout=0):
        """Copy the oldest finished read into buf and queue it again. The timeout is ignored."""
        if not self.urbs:
            for _ in range(self.COUNT):
                data = ctypes.create_string_buffer(self.SIZE)
                urb = Urb(
                    type=self.BULK,
                    endpoint=ep,
                    buffer=ctypes.addressof(data),
                    buffer_length=self.SIZE,
                )
                self.urbs[ctypes.addressof(urb)] = (urb, data)
                self._submit(urb)
        done = ctypes.c_void_p()
        while self.libc.ioctl(self.fd, self.REAP, ctypes.byref(done)) != 0:
            code = ctypes.get_errno()
            if code != errno.EINTR:
                raise usbfs.UsbError(code, os.strerror(code))
        urb, data = self.urbs[done.value]
        if urb.status:
            raise usbfs.UsbError(-urb.status, os.strerror(-urb.status))
        n = urb.actual_length
        ctypes.memmove(buf, data, n)
        QueuedReads.answered = True
        self._submit(urb)
        return n


def ios(*args, timeout=10):
    """Run a go-ios command. Returns the JSON objects it printed, or None when it failed."""
    try:
        done = subprocess.run(["ios", *args], capture_output=True, text=True, timeout=timeout)
    except subprocess.TimeoutExpired:
        return None
    if done.returncode:
        return None
    out = []
    for line in done.stdout.splitlines():
        try:
            out.append(json.loads(line))
        except ValueError:
            continue
    return out


def locked():
    """Whether the phone is locked. A phone that cannot be asked counts as unlocked."""
    return any(
        isinstance(line, dict) and line.get("PasswordProtected") is True
        for line in ios("lockdown", "get", timeout=5) or []
    )


def restart_screen_daemon(stop):
    """Restart the daemon on the phone that serves its screen, and return whether that worked.

    The daemon sometimes lets go of the USB interface for good. The phone then ignores every capture until
    the daemon starts again, and a USB reset does not help. This needs Developer Mode and a mounted
    developer image. It also cuts the sound on the phone for a moment.
    """
    with socket.socket() as probe:
        probe.bind(("127.0.0.1", 0))
        port = f"--tunnel-info-port={probe.getsockname()[1]}"
    with tempfile.TemporaryDirectory(prefix="iphone-mirror-") as pairing:
        tunnel = subprocess.Popen(
            ["ios", "tunnel", "start", "--userspace", port, f"--pair-record-path={pairing}"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        try:
            end = time.monotonic() + 15
            while not any(ios("tunnel", "ls", port, timeout=3) or []):
                if time.monotonic() > end or tunnel.poll() is not None or stop.wait(0.3):
                    return False
            return ios("kill", f"--process={SCREEN_DAEMON}", port, timeout=20) is not None
        finally:
            tunnel.terminate()
            try:
                tunnel.wait(5)
            except subprocess.TimeoutExpired:
                tunnel.kill()
                tunnel.wait()


class Mirror(Gtk.Application):
    """The window, the decoder behind it and the thread that talks to the phone."""

    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.DEFAULT_FLAGS)
        self.window = None
        self.stop = screencap.StopFlag()
        self.size = None

    def do_activate(self):
        if self.window:
            self.window.present()
            return

        self.pipeline = Gst.parse_launch(PIPELINE)
        self.src = self.pipeline.get_by_name("src")
        bus = self.pipeline.get_bus()
        bus.add_signal_watch()
        bus.connect("message::error", self.on_error)

        css = Gtk.CssProvider()
        css.load_from_string(CSS)
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

        paintable = self.pipeline.get_by_name("sink").props.paintable
        # The phone has over twice the pixels of the window. Plain linear scaling makes text shimmer.
        paintable.props.use_scaling_filter = True
        paintable.props.scaling_filter = Gsk.ScalingFilter.TRILINEAR
        picture = Gtk.Picture(paintable=paintable, content_fit=Gtk.ContentFit.CONTAIN)
        self.label = Gtk.Label(wrap=True, justify=Gtk.Justification.CENTER)
        overlay = Gtk.Overlay(child=picture)
        overlay.add_overlay(self.label)

        self.window = Gtk.ApplicationWindow(
            application=self, title="iPhone", child=overlay, decorated=False
        )
        self.resize(1206, 2622)
        self.show_status("Connecting to the iPhone")
        self.window.present()

        self.pipeline.set_state(Gst.State.PLAYING)
        self.thread = threading.Thread(target=self.capture, name="capture")
        self.thread.start()

    def do_shutdown(self):
        """End the session with the phone before exiting, or the phone keeps its capture running."""
        self.stop.set()
        if self.window:
            self.thread.join()
            self.pipeline.set_state(Gst.State.NULL)
        Gtk.Application.do_shutdown(self)

    def resize(self, width, height):
        """Fit the window to a picture of this size, at most 85% of the monitor."""
        if self.size == (width, height):
            return
        self.size = (width, height)
        area = Gdk.Display.get_default().get_monitors()[0].get_geometry()
        scale = 0.85 * min(area.width / width, area.height / height)
        self.window.set_default_size(round(width * scale), round(height * scale))

    def show_status(self, text):
        self.label.set_text(text)
        self.label.set_visible(bool(text))

    def on_error(self, _bus, message):
        error, debug = message.parse_error()
        print(f"{error.message}\n{debug}", file=sys.stderr, flush=True)
        self.show_status(error.message)

    def status(self, text):
        """Called by the capture thread with what the user should know, or "" when all is well."""
        GLib.idle_add(self.show_status, text)

    def event(self, ev):
        """Called by the capture thread with every message that carries media."""
        if isinstance(ev, valeria.Audio):
            return
        if ev.format and ev.format["avcc"]:
            width, height = ev.format["width"], ev.format["height"]
            caps = (
                f"{H264},width={width},height={height},codec_data=(buffer){ev.format['avcc'].hex()}"
            )
            self.src.set_property("caps", Gst.Caps.from_string(caps))
            GLib.idle_add(self.resize, width, height)
        if ev.data:
            self.src.emit("push-buffer", Gst.Buffer.new_wrapped(ev.data))

    def wait_for_replug(self, seconds):
        """Wait this long, or less when the phone is unplugged or the window closes."""
        end = time.monotonic() + seconds
        while usbfs.apple_devices() and time.monotonic() < end:
            if self.stop.wait(1):
                return

    def capture(self):
        """Mirror the phone until the window closes, waiting for it whenever it is unplugged.

        Asking for audio would take the sound off the phone's own speaker.
        """

        def log(line):
            print(line, file=sys.stderr, flush=True)

        repaired = False

        def ready():
            nonlocal repaired
            repaired = False
            self.status("")

        while not self.stop.is_set():
            if not usbfs.apple_devices():
                repaired = False
                self.status("Plug in the iPhone and unlock it")
            elif locked():
                self.status("Unlock the iPhone")
            else:
                code = screencap.run(
                    None,
                    self,
                    self.stop,
                    log,
                    audio=False,
                    ready=ready,
                    opener=QueuedReads,
                )
                if code == 1:
                    self.status("Could not start the capture, trying again")
                elif code == 3:
                    self.status("The iPhone does not offer its screen over USB")
                elif code == 4 and not QueuedReads.answered:
                    if not repaired:
                        log(f"the iPhone does not answer, restarting {SCREEN_DAEMON} on it")
                        self.status("The iPhone does not answer, repairing it")
                        repaired = restart_screen_daemon(self.stop)
                        log("restarted" if repaired else "the restart failed")
                    else:
                        repaired = False
                    if not repaired:
                        self.status("The iPhone does not answer. Restart it if this stays.")
                        self.wait_for_replug(GIVE_UP_S)
            self.stop.wait(1)


def main():
    Gst.init(None)
    app = Mirror()
    for sig in (signal.SIGINT, signal.SIGTERM):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, app.quit)
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
