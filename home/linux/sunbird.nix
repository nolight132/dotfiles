{
  config,
  lib,
  pkgs,
  ...
}:

let
  phoenixVersion = "2.0.101321";
  sunbirdVersion = "0.8.4";
  pluginsVersion = "0.5.1";

  phoenixDistro = pkgs.fetchurl {
    url = "https://stable.dl2.discordapp.net/distro/phoenix/stable/linux/x64/${phoenixVersion}/full.distro";
    hash = "sha256-UMvHljG9H0JvAbd1MzwMLVeapOVlwifYu7X+OMYShXc=";
  };

  sunbirdSite = pkgs.fetchurl {
    url = "https://github.com/sunbird-tools/sunbird/releases/download/v${sunbirdVersion}/site.tar.gz";
    hash = "sha256-MN6t8Nd8hZN2SdoVxlOTET18wyrqcxzPReAawQYGoSo=";
  };

  # Sunbird stopped bundling fakenitro and ships it from its separate plugins repository.
  fakenitro = pkgs.fetchurl {
    url = "https://github.com/sunbird-tools/plugins/releases/download/v${pluginsVersion}/fakenitro.wasm";
    hash = "sha256-MX//h1juyHsDyqW4dIkhWMn78f1U+Lh9rWRwJHk5B+w=";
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

  # native-titlebar stays out because Discord fills a server-decorated window with opaque black,
  # which hides the translucent theme. The theme hides Discord's window buttons instead.
  sunbirdAssets = pkgs.runCommand "sunbird-assets-${sunbirdVersion}" { } ''
    mkdir -p "$out"
    tar -xzf "${sunbirdSite}" -C "$out" --strip-components=1 \
      plugins/libphoenix-linux-x86_64.so \
      plugins/desktop-themes.wasm \
      plugins/no-telemetry.wasm \
      plugins/scroll-speed-fix.wasm \
      plugins/silent-typing.wasm
  '';

  sunbirdDesktopItem = pkgs.makeDesktopItem {
    name = "sunbird";
    desktopName = "Sunbird";
    genericName = "Internet Messenger";
    comment = "Discord Phoenix with Sunbird";
    icon = "discord";
    exec = "novpn sunbird %u";
    terminal = false;
    startupNotify = true;
    startupWMClass = "com.discord.libdiscord";
    categories = [
      "Network"
      "InstantMessaging"
    ];
  };

  # Discord 2.0.100825 and later read the login from a keyring service named for the
  # channel, so the first start after an upgrade would sign out. This copies each saved
  # login there once, as Sunbird's own launcher does, and leaves the original in place.
  copyLogin = pkgs.writeShellScript "sunbird-copy-login" ''
    marker="${sunbirdHome}/login-copied"
    [ -e "$marker" ] && exit 0
    secret_tool=${pkgs.libsecret}/bin/secret-tool
    old=com.discord.libdiscord.storage
    new=com.discord.libdiscord.storage.integrated
    for user in $("$secret_tool" search --all --unlock service "$old" 2>&1 >/dev/null |
      ${pkgs.gnused}/bin/sed -n 's/^attribute\.username = //p'); do
      [ -z "$("$secret_tool" search service "$new" username "$user" 2>&1 >/dev/null)" ] || continue
      login=$("$secret_tool" lookup service "$old" username "$user" 2>/dev/null)
      [ -n "$login" ] || continue
      printf %s "$login" | "$secret_tool" store --label="$user@$new:default" \
        application rust-keyring service "$new" target default username "$user" || exit 0
    done
    mkdir -p "${sunbirdHome}"
    : >"$marker"
  '';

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
      ${copyLogin}
      export LD_PRELOAD="${sunbirdAssets}/libphoenix-linux-x86_64.so''${LD_PRELOAD:+:$LD_PRELOAD}"
      exec "${discordPhoenix}/bin/discord-phoenix" "$@"
    '';

    extraInstallCommands = ''
      mkdir -p "$out/share/applications"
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
    "discord-phoenix/sunbird/plugins/fakenitro.wasm".source = fakenitro;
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
