{ pkgs, ... }:

{
  # Lets this machine reach an iPhone over USB.
  services.usbmuxd.enable = true;

  # Mode 2 keeps the phone in the USB configuration that carries its screen capture. By default
  # usbmuxd switches the phone back to one without it.
  systemd.services.usbmuxd.environment.USBMUXD_DEFAULT_DEVICE_MODE = "2";

  # iphone-mirror repairs a stuck phone through usbmuxd, so it has to come back after a crash.
  systemd.services.usbmuxd.serviceConfig.Restart = "on-failure";

  # The screen capture opens the phone as the logged-in user. The uaccess tag only works in a rule
  # file that sorts before 73-seat-late.rules, which rules out services.udev.extraRules.
  services.udev.packages = [
    (pkgs.writeTextDir "lib/udev/rules.d/70-iphone.rules" ''
      SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="05ac", TAG+="uaccess"
    '')
  ];
}
