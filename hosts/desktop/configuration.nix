{ inputs, pkgs, ... }:

{
  imports = [
    inputs.home-manager.nixosModules.home-manager
    ./hardware-configuration.nix
    ../../common/nix.nix
    ../../common/locale.nix
    ./boot.nix
    ./steam.nix
    ./t3code.nix
    ./tailscale.nix
    ./desktop
    ./hardware
    ./services
  ];

  boot.kernelPackages = pkgs.linuxPackages_latest;

  networking = {
    hostName = "nixos";
    networkmanager.enable = true;
  };

  programs = {
    fish.enable = true;
    nix-ld.enable = true;
    nh = {
      enable = true;
      flake = "/home/nolight/Dotfiles";
    };
  };

  users.users."nolight" = {
    isNormalUser = true;
    description = "nolight";
    extraGroups = [
      "networkmanager"
      "wheel"
      "docker"
    ];

    shell = pkgs.fish;
  };

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-bak";
    extraSpecialArgs = { inherit inputs; };
    users."nolight" = import ./home.nix;
  };

  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
    priority = 100;
  };

  swapDevices = [
    {
      device = "/swapfile";
      size = 8 * 1024;
    }
  ];

  fileSystems."/nix".options = [
    "subvol=nix"
    "compress=zstd"
  ];

  fileSystems."/home".options = [
    "subvol=home"
    "compress=zstd"
  ];

  fileSystems."/".options = [
    "compress=zstd"
  ];

  system.stateVersion = "26.05";
}
