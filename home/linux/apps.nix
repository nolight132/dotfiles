{ pkgs, inputs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;
in
{
  home.packages = with pkgs; [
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

    # Development
    bruno
    godot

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
    vcmi
    vinegar

    # Art
    krita
    aseprite
    blender

    # Misc
    obs-studio
    qbittorrent
    proton-vpn
    mangohud
  ];
}
