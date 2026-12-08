{ inputs, pkgs, ... }:

{
  imports = [
    inputs.home-manager.darwinModules.home-manager
    ../../common/nix.nix
    ./skhd.nix
    ./yabai.nix
  ];

  nixpkgs.hostPlatform = "aarch64-darwin";

  system.primaryUser = "nolight";
  time.timeZone = "Europe/Warsaw";

  users.users."nolight" = {
    name = "nolight";
    home = "/Users/nolight";
  };

  programs.fish.enable = true;
  environment.shells = [ pkgs.fish ];

  nix.optimise.automatic = true;
  nix.gc = {
    automatic = true;
    interval = {
      Weekday = 0;
      Hour = 3;
      Minute = 0;
    };
    options = "--delete-older-than 30d";
  };

  environment.systemPackages = with pkgs; [
    nix-output-monitor
    nh
  ];

  environment.variables.NH_FLAKE = "/Users/nolight/Dotfiles";

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-bak";
    extraSpecialArgs = { inherit inputs; };
    users."nolight" = import ./home.nix;
  };

  system.stateVersion = 6;
}
