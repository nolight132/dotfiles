{ ... }:

{
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.blueman.enable = true;

  # Without xpadneo the kernel drives a Bluetooth Xbox controller through
  # hid-generic, which reports a wrong button and axis layout to games.
  hardware.xpadneo.enable = true;
}
