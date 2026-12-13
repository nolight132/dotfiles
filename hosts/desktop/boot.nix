{ ... }:

{
  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;

    plymouth.enable = false;
    # TODO: restore quiet boot (consoleLogLevel 3, "quiet", show_status=auto, udev.log_level=3)
    # once the random black screen at boot is caught.
    consoleLogLevel = 7;
    kernelParams = [
      "rd.systemd.show_status=true"
      "systemd.show_status=true"

      # Turn a frozen boot into a panic so efi-pstore keeps the trace for systemd-pstore.
      "softlockup_panic=1"
      "nmi_watchdog=panic"
    ];

    # Alt+SysRq lets a black-screened boot prove it is alive and sync its journal before a reset.
    kernel.sysctl."kernel.sysrq" = 1;
    loader.timeout = 1;
    initrd.kernelModules = [ "amdgpu" ];

    tmp.cleanOnBoot = true;
  };

  systemd.services.NetworkManager-wait-online.enable = false;
}
