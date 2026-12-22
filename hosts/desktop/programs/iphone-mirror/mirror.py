#!/usr/bin/env python3
"""Shows the screen of an iPhone plugged in over USB in a window, view only.

The capture protocol comes from iphone-control. This file adds a USB reader that never lets the
phone wait and a GTK 4 window that displays the decoded frames straight from GPU memory.
"""

import ctypes
import errno
import os
import signal
import sys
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

# A phone that is ready to stream says so within 0.1 s. One that needs a USB reset first stays silent,
# and the default of 3 s only delays that reset.
screencap.FIRST_MESSAGE_S = 1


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

    def __init__(self, node):
        super().__init__(node)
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
        self._submit(urb)
        return n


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

    def capture(self):
        """Mirror the phone until the window closes, waiting for it whenever it is unplugged.

        Asking for audio would take the sound off the phone's own speaker.
        """

        def log(line):
            print(line, file=sys.stderr, flush=True)

        while not self.stop.is_set():
            if usbfs.apple_devices():
                code = screencap.run(
                    None,
                    self,
                    self.stop,
                    log,
                    audio=False,
                    ready=lambda: self.status(""),
                    opener=QueuedReads,
                )
                if code == 1:
                    self.status("Could not start the capture, trying again")
                elif code == 3:
                    self.status("The iPhone does not offer its screen over USB")
            else:
                self.status("Plug in the iPhone and unlock it")
            self.stop.wait(1)


def main():
    Gst.init(None)
    app = Mirror()
    for sig in (signal.SIGINT, signal.SIGTERM):
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, sig, app.quit)
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
