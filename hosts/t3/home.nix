{ ... }:

{
  imports = [
    ../../home/common
  ];

  programs.fish.functions.nrs = ''
    sudo nixos-rebuild switch --flake ~/Dotfiles#t3 $argv
  '';

  programs.git = {
    settings.credential."https://gist.github.com".helper = "!gh auth git-credential";

    # The key exists only on the /home/node volume. Without it every commit fails.
    signing = {
      format = "ssh";
      key = "~/.ssh/git-signing.pub";
      signByDefault = true;
    };
  };

  home.stateVersion = "26.05";
}
