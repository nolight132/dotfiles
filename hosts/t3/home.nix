{ ... }:

{
  imports = [
    ../../home/common
  ];

  programs.fish.functions.nrs = ''
    sudo nixos-rebuild switch --flake ~/Dotfiles#t3 $argv
  '';

  programs.git.settings.credential."https://gist.github.com".helper = "!gh auth git-credential";

  home.stateVersion = "26.05";
}
