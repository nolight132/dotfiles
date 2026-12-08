{
  config,
  lib,
  pkgs,
  ...
}:

let
  inherit (pkgs.stdenv.hostPlatform) isLinux isDarwin;
in
{
  programs.ghostty = lib.mkIf isLinux {
    enable = true;

    settings = {
      config-file = "~/.config/ghostty/themes/rosepuccin";
      freetype-load-flags = "no-hinting";

      background-opacity = "0.88";
      background-opacity-cells = true;

      font-family = "JetBrains Mono";
      font-style = "Medium";
      font-size = 11;
      font-feature = [
        "-calt"
        "-liga"
        "-dlig"
      ];

      adjust-cell-height = "20%";
      mouse-hide-while-typing = true;
      window-decoration = "none";
      confirm-close-surface = false;
      app-notifications = "no-clipboard-copy";
    };
  };

  systemd.user.services.ghostty = lib.mkIf isLinux {
    Unit = {
      Description = "Ghostty";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };

    Service = {
      ExecStart = "${config.programs.ghostty.package}/bin/ghostty --gtk-single-instance=true";
      Restart = "on-failure";
      RestartSec = 1;
    };

    Install.WantedBy = [ "graphical-session.target" ];
  };

  xdg.configFile."ghostty/config" = lib.mkIf isDarwin {
    text = ''
      config-file = ?~/.config/ghostty/themes/matugen
      background-opacity = 0.82
      background-opacity-cells = true
      background-blur = 100
      macos-titlebar-style = hidden
      macos-option-as-alt = left
      font-size = 14
    '';
  };
}
