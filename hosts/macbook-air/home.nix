{ config, lib, ... }:

{
  imports = [
    ../../home/common
    ../../home/workstation
    ../../home/darwin
  ];

  programs.man.generateCaches = false;

  programs.fish = {
    shellAliases.files = "open .";

    functions.nrs = ''
      nh darwin switch ~/Dotfiles -H macbook-air $argv
    '';

    loginShellInit = lib.mkAfter ''
      if test -d /opt/homebrew/bin; and not contains /opt/homebrew/bin $PATH
          set -ga PATH /opt/homebrew/bin /opt/homebrew/sbin
      end
    '';
  };

  home.sessionVariables = {
    PNPM_HOME = "${config.home.homeDirectory}/Library/pnpm";
    GOBIN = "${config.home.homeDirectory}/.local/share/go/bin";
  };

  home.sessionPath = [
    "${config.home.homeDirectory}/Library/pnpm"
    "/etc/profiles/per-user/nolight/bin"
    "/run/current-system/sw/bin"
    "/nix/var/nix/profiles/default/bin"
  ];

  home.stateVersion = "26.05";
}
