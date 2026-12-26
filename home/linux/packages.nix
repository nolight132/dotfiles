{ pkgs, inputs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;

  # The Python project is called proton-vpn-gtk-app, so nixpkgs' metadata check rejects the name.
  # TODO: drop this override once https://github.com/NixOS/nixpkgs/pull/607213 reaches flake.lock.
  proton-vpn = pkgs.proton-vpn.overrideAttrs { dontCheckPythonMetadata = true; };
in
{
  home.packages = with pkgs; [
    # Development
    gcc
    just
    rustc
    cargo
    rustfmt
    clippy
    rust-analyzer
    rustPlatform.rustLibSrc
    go
    gopls
    uv
    bun
    nodejs
    bubblewrap
    ripgrep
    jq
    nixpkgs-review
    bruno
    godot
    inputs.delta.packages.${system}.delta

    # CLI
    chafa
    ddcutil
    obs-cmd
    ffmpeg
    inputs.wayzoomy.packages.${system}.default
    amdgpu_top
    nvtop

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

    # Communication
    telegram-desktop
    element-desktop

    # Music
    spotify
    inputs.sonora.packages.${system}.default

    # Gaming
    osu-lazer-bin
    prismlauncher
    openjdk25
    vinegar

    # Art
    krita
    blender

    # Misc
    obs-studio
    qbittorrent
    proton-vpn
    mangohud
  ];
}
