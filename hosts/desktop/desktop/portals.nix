{ lib, pkgs, ... }:

{
  xdg.portal = {
    enable = true;

    extraPortals = with pkgs; [
      xdg-desktop-portal-gtk
      xdg-desktop-portal-gnome
    ];

    config.common.default = [
      "gnome"
      "gtk"
    ];
  };

  systemd.user.services =
    lib.genAttrs [ "xdg-desktop-portal" "xdg-desktop-portal-gnome" "xdg-desktop-portal-gtk" ]
      (_: {
        restartIfChanged = false;
        enableDefaultPath = false;
      });
}
