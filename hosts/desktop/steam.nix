{
  inputs,
  lib,
  pkgs,
  ...
}:

{
  nixpkgs.overlays = [
    inputs.millennium.overlays.default
  ];

  programs.steam = lib.mkIf pkgs.stdenv.hostPlatform.isx86_64 {
    enable = true;

    package = pkgs.millennium-steam.override {
      extraPkgs = _: [
        pkgs.kdePackages.breeze
      ];
    };
  };
}
