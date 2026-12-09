{
  config,
  lib,
  pkgs,
  ...
}:

let
  phoenixVersion = "0.1.0.2498";
  sunbirdVersion = "0.8.0";

  phoenixDistro = pkgs.fetchurl {
    url = "https://development.dl2.discordapp.net/distro/phoenix/development/linux/x64/2.0.1/full.distro";
    hash = "sha256-HBLOjhvHxbapC8wt4s+F9R3gOUfHZTjxF+Q3zo+lI9c=";
  };

  sunbirdSite = pkgs.fetchurl {
    url = "https://github.com/sunbird-tools/sunbird/releases/download/v${sunbirdVersion}/site.tar.gz";
    hash = "sha256-aCJgeBFKYbQClWjSZNtDOwjdQzTLHWqt303ETGdjBV8=";
  };

  discordPhoenix =
    pkgs.runCommand "discord-phoenix-${phoenixVersion}"
      {
        nativeBuildInputs = [ pkgs.brotli ];
      }
      ''
        mkdir -p "$out"
        brotli -dc "${phoenixDistro}" | tar -x -C "$out" --strip-components=1 files
      '';

  sunbirdAssets = pkgs.runCommand "sunbird-assets-${sunbirdVersion}" { } ''
    mkdir -p "$out"
    tar -xzf "${sunbirdSite}" -C "$out" --strip-components=1 \
      plugins/libphoenix-linux-x86_64.so \
      plugins/desktop-themes.wasm \
      plugins/fakenitro.wasm \
      plugins/native-titlebar.wasm \
      plugins/no-telemetry.wasm \
      plugins/scroll-speed-fix.wasm \
      plugins/silent-typing.wasm
  '';

  sunbirdDesktopItem = pkgs.makeDesktopItem {
    name = "sunbird";
    desktopName = "Sunbird";
    genericName = "Internet Messenger";
    comment = "Discord Phoenix with Sunbird";
    icon = "com.discord.libdiscord";
    exec = "sunbird %u";
    terminal = false;
    startupNotify = true;
    startupWMClass = "com.discord.libdiscord";
    categories = [
      "Network"
      "InstantMessaging"
    ];
  };

  # Discord Phoenix bundles a native GPUI binary plus CEF helpers and dynamically loads
  # graphics, Wayland, and audio libraries at runtime, so run it inside an FHS environment
  # with Sunbird's loader preloaded directly into the client process.
  sunbird = pkgs.buildFHSEnv {
    pname = "sunbird";
    version = "${sunbirdVersion}-phoenix-${phoenixVersion}";

    targetPkgs =
      p: with p; [
        alsa-lib
        at-spi2-atk
        at-spi2-core
        atk
        bzip2
        cairo
        cups
        curl
        dbus
        expat
        fontconfig
        freetype
        gdk-pixbuf
        glib
        gtk3
        harfbuzz
        libappindicator-gtk3
        libcap
        libdbusmenu-gtk3
        libdrm
        libffi
        libgbm
        libglvnd
        libnotify
        libpulseaudio
        libsecret
        libuuid
        libva
        libx11
        libxcb
        libxcb-image
        libxcb-keysyms
        libxcb-render-util
        libxcb-wm
        libxcomposite
        libxcursor
        libxdamage
        libxext
        libxfixes
        libxi
        libxkbcommon
        libxrandr
        libxrender
        libxscrnsaver
        libxshmfence
        libxtst
        mesa
        nspr
        nss
        openssl
        pango
        pciutils
        pipewire
        python3
        stdenv.cc.cc.lib
        systemd
        udev
        vulkan-loader
        wayland
        xdg-utils
        xz
        zlib
        zstd
      ];

    runScript = pkgs.writeShellScript "sunbird-run" ''
      export LD_PRELOAD="${sunbirdAssets}/libphoenix-linux-x86_64.so''${LD_PRELOAD:+:$LD_PRELOAD}"
      exec "${discordPhoenix}/bin/discord-phoenix" "$@"
    '';

    extraInstallCommands = ''
      mkdir -p "$out/share/applications" "$out/share/icons"
      cp -r "${discordPhoenix}/share/icons/"* "$out/share/icons/"
      cp "${sunbirdDesktopItem}/share/applications/sunbird.desktop" "$out/share/applications/"
    '';
  };

  sunbirdHome = "${config.xdg.dataHome}/discord-phoenix/sunbird";

  defaultLauncherConf = pkgs.writeText "sunbird-launcher.conf" ''
    onboarded=true
    auto_start=false
    start_minimized=false
    auto_update=false
    patch_build_expiry=true
    developer_mode=false
    channel=stable
  '';

  defaultThemesJson = pkgs.writeText "sunbird-themes.json" (
    builtins.toJSON {
      active = "rosepuccin.theme.css";
    }
  );
in
{
  home.packages = [ sunbird ];

  xdg.dataFile = {
    "discord-phoenix/sunbird/plugins/desktop-themes.wasm".source =
      "${sunbirdAssets}/desktop-themes.wasm";
    "discord-phoenix/sunbird/plugins/fakenitro.wasm".source = "${sunbirdAssets}/fakenitro.wasm";
    "discord-phoenix/sunbird/plugins/native-titlebar.wasm".source =
      "${sunbirdAssets}/native-titlebar.wasm";
    "discord-phoenix/sunbird/plugins/no-telemetry.wasm".source = "${sunbirdAssets}/no-telemetry.wasm";
    "discord-phoenix/sunbird/plugins/scroll-speed-fix.wasm".source =
      "${sunbirdAssets}/scroll-speed-fix.wasm";
    "discord-phoenix/sunbird/plugins/silent-typing.wasm".source = "${sunbirdAssets}/silent-typing.wasm";
  };

  # Seed mutable Sunbird state once so Sunbird's settings UI can update it without fighting read-only store links.
  home.activation.sunbirdConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${sunbirdHome}/themes"
    if [ ! -e "${sunbirdHome}/launcher.conf" ]; then
      run install -m 644 "${defaultLauncherConf}" "${sunbirdHome}/launcher.conf"
    fi
    if [ ! -e "${sunbirdHome}/themes.json" ]; then
      run install -m 644 "${defaultThemesJson}" "${sunbirdHome}/themes.json"
    fi
  '';
}
