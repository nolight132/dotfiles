{
  config,
  lib,
  pkgs,
  ...
}:

let
  waydroid = config.virtualisation.waydroid.package;

  # Google's ARM translation from an Android 13 Chromebook, so arm64-only apps run on this CPU.
  # Its binfmt_misc files stay out because the container shares that table with the host. Apps do
  # not need them.
  armTranslation = pkgs.runCommand "waydroid-arm-translation" { } ''
    mkdir -p $out/etc
    cd ${
      pkgs.fetchFromGitHub {
        owner = "supremegamers";
        repo = "vendor_google_proprietary_ndk_translation-prebuilt";
        rev = "68734c52556d3d7a6db34c603dd9276915c29f2f";
        hash = "sha256-hYpCOuyL/XkjONU7KfE6CU+14jbSzp9JBc8NmET6jXw=";
      }
    }/prebuilts
    cp -r bin lib lib64 $out/
    cp etc/*.txt $out/etc/
  '';

  properties = {
    "ro.product.cpu.abilist" = "x86_64,x86,arm64-v8a,armeabi-v7a,armeabi";
    "ro.product.cpu.abilist32" = "x86,armeabi-v7a,armeabi";
    "ro.product.cpu.abilist64" = "x86_64,arm64-v8a";
    "ro.dalvik.vm.native.bridge" = "libndk_translation.so";
    "ro.dalvik.vm.isa.arm" = "x86";
    "ro.dalvik.vm.isa.arm64" = "x86_64";
    "ro.ndk_translation.version" = "0.2.3";
  };

  # adb keeps its key under $HOME/.android and has no option for another place.
  adbHome = "${config.users.users.nolight.home}/.local/share/android";
  adb = pkgs.writeShellScriptBin "adb" ''
    export HOME="${adbHome}"
    mkdir -p "$HOME"
    exec ${pkgs.android-tools}/bin/adb "$@"
  '';

  # Opens Android as a phone in an ordinary window. It gives the screen a Pixel 11's resolution,
  # density and gesture navigation and shows it through scrcpy, since Waydroid's own windows
  # neither resize nor scroll well.
  waydroid-phone = pkgs.writeShellApplication {
    name = "waydroid-phone";
    runtimeInputs = [
      adb
      waydroid
      pkgs.gawk
      pkgs.gnugrep
      pkgs.scrcpy
      config.systemd.package
    ];
    text = ''
      if ! waydroid status | grep -q 'Session:.*RUNNING'; then
        systemctl --user stop waydroid-session 2>/dev/null || true
        systemd-run --user --collect --unit=waydroid-session waydroid session start
      fi

      booted=
      for _ in {1..60}; do
        if [ "$(waydroid prop get sys.boot_completed 2>/dev/null)" = 1 ]; then
          booted=1
          break
        fi
        sleep 1
      done
      if [ -z "$booted" ]; then
        echo "waydroid-phone: Android did not start, see journalctl --user -u waydroid-session" >&2
        exit 1
      fi

      # Without this Waydroid freezes the container once its own screen times out.
      waydroid prop set persist.waydroid.suspend false

      # Waydroid opens a window of its own for the app named here, and keeps doing so after
      # `waydroid app launch` has set it once.
      waydroid prop set waydroid.active_apps none

      device=$(waydroid status | awk '/IP address/ { print $3 }'):5555
      for _ in {1..20}; do
        adb connect "$device" >/dev/null || true
        [ "$(adb -s "$device" get-state 2>/dev/null)" = device ] && break
        sleep 1
      done

      adb -s "$device" shell '
        wm size 1080x2424
        wm density 420
        cmd overlay enable-exclusive --category com.android.internal.systemui.navbar.gestural
        # Waydroid hides the status bar.
        settings delete global policy_control
      ' >/dev/null

      # Sound reaches PipeWire from Waydroid itself.
      exec scrcpy --serial="$device" --no-audio --video-bit-rate=24M --keep-active \
        --window-title="Pixel 11" --window-height=1200
    '';
  };

  launcher = pkgs.makeDesktopItem {
    name = "waydroid-phone";
    desktopName = "Android Phone";
    comment = "Open Android in a Pixel 11 sized window";
    exec = "${config.systemd.package}/bin/systemd-cat -t waydroid-phone ${lib.getExe waydroid-phone}";
    icon = "phone";
    categories = [ "Utility" ];
  };
in
{
  virtualisation.waydroid = {
    enable = true;

    # The kernel has no legacy iptables tables, which the default package needs for its network.
    # Waydroid writes a launcher entry for every Android app, and each of those opens the app in a
    # window of its own. The patch hides them all, since apps are opened inside the phone.
    package = pkgs.waydroid-nftables.overrideAttrs (old: {
      postPatch = (old.postPatch or "") + ''
        substituteInPlace tools/services/user_manager.py \
          --replace-fail 'if packageName in system_apps and not glib_key_file_has_value' \
            'if not glib_key_file_has_value'
      '';
    });
  };

  environment.systemPackages = [
    adb
    launcher
    waydroid-phone
  ];

  # D-Bus starts the container when a session asks for it, so it does not run from boot.
  systemd.services.waydroid-container.wantedBy = lib.mkForce [ ];

  # Downloads the LineageOS images on the first start, about 1 GB, and puts the ARM translation
  # and the owner's adb key into the overlay Waydroid mounts over the Android root.
  systemd.services.waydroid-setup = {
    description = "Set up Waydroid's LineageOS images and ARM translation";
    requiredBy = [ "waydroid-container.service" ];
    before = [ "waydroid-container.service" ];
    path = [
      waydroid
      pkgs.crudini
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      if [ ! -f /var/lib/waydroid/waydroid.cfg ] || [ ! -d /var/lib/waydroid/rootfs ]; then
        waydroid init -s VANILLA
      fi

      rm -rf /var/lib/waydroid/overlay/system
      cp -r --no-preserve=ownership ${armTranslation} /var/lib/waydroid/overlay/system
      chmod -R u+w /var/lib/waydroid/overlay/system

      if [ -f ${adbHome}/.android/adbkey.pub ]; then
        install -m 644 ${adbHome}/.android/adbkey.pub /var/lib/waydroid/overlay/adb_keys
      fi

      crudini --del /var/lib/waydroid/waydroid.cfg properties

      ${lib.concatStringsSep "\n" (
        lib.mapAttrsToList (
          name: value: "crudini --set /var/lib/waydroid/waydroid.cfg properties ${name} ${value}"
        ) properties
      )}
      waydroid upgrade --offline
    '';
  };
}
