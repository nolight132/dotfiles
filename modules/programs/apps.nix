{
  lib,
  pkgs,
  inputs,
  ...
}:

let
  system = pkgs.stdenv.hostPlatform.system;

  reaper = pkgs.symlinkJoin {
    name = "reaper";
    paths = [ (pkgs.reaper.override { jackLibrary = pkgs.pipewire.jack; }) ];

    nativeBuildInputs = [ pkgs.makeWrapper ];

    postBuild = ''
      wrapProgram $out/bin/reaper \
        --run '${lib.getExe pkgs.yabridgectl} sync --prune >/dev/null 2>&1 || true'
    '';
  };

  neural-amp-modeler-lv2 = pkgs.neural-amp-modeler-lv2.overrideAttrs (old: {
    postPatch = (old.postPatch or "") + ''
      find . -name CMakeLists.txt -exec sed -i -E \
        '/source_group\(TREE/!s/source_group\(([^ ]+) \$\{CMAKE_CURRENT_SOURCE_DIR\} FILES/source_group(\1 FILES/' {} +
    '';
  });
in
{
  services.gvfs.enable = true;

  environment.systemPackages = (
    with pkgs;
    [
      # System
      nautilus
      clapper
      file-roller
      libreoffice
      ffmpegthumbnailer
      tumbler
      evince
      sushi
      video-trimmer
      loupe
      kdePackages.filelight

      # Browsers
      inputs.helium.packages.${system}.default
      (pkgs.symlinkJoin {
        name = "zen-browser";
        paths = [ inputs.zen-browser.packages.${system}.default ];

        nativeBuildInputs = [ pkgs.makeWrapper ];

        postBuild = ''
          wrapProgram $out/bin/zen \
            --set MOZ_GTK_TITLEBAR_DECORATION none
        '';
      })

      # Development
      bruno
      godot

      # Communication
      telegram-desktop
      vesktop
      element-desktop

      # Music
      reaper
      yabridge
      yabridgectl
      wineWow64Packages.yabridge
      ratatouille-lv2
      neural-amp-modeler-lv2
      neuralrack
      calf
      guitarix-vst
      spotify
      inputs.sonora.packages.${system}.default

      # Gaming
      osu-lazer-bin
      prismlauncher
      openjdk25
      vcmi
      vinegar

      # Art
      krita
      aseprite
      inputs.photocraft.packages.${system}.default
      blender

      # Misc
      obs-studio
      qbittorrent
      proton-vpn
      mangohud

      # Uni bullshit (doesn't even fucking work)
      # cisco-packet-tracer_9
    ]
  );
}
