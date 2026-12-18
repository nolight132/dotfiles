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

    # Builds the system under nom as the user, then sets the system profile and activates it.
    functions.nrs = ''
      set -l system (nom build --no-link --print-out-paths ~/Dotfiles#darwinConfigurations.macbook-air.system $argv)
      or return

      sudo nix-env --profile /nix/var/nix/profiles/system --set $system
      and sudo $system/activate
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
