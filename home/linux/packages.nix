{ pkgs, inputs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;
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

    # User
    chafa
    ddcutil
    obs-cmd
    ffmpeg
    inputs.wayzoomy.packages.${system}.default
    amdgpu_top
    nvtop
  ];
}
