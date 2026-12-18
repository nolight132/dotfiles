{ pkgs, inputs, ... }:

let
  system = pkgs.stdenv.hostPlatform.system;
in
{
  home.packages = with pkgs; [
    bat
    btop
    cmake
    fzf
    gh
    nix-output-monitor
    sccache
    tea
    unzip
    vim
    wget
    zip
    inputs.nls.packages.${system}.default
  ];
}
