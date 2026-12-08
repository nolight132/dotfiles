{ pkgs, ... }:

{
  home.packages = [ pkgs.vicinae ];

  systemd.user.services.vicinae = {
    Unit = {
      Description = "Vicinae";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };

    Service = {
      ExecStart = "${pkgs.vicinae}/bin/vicinae server";
      ExecStopPost = "-${pkgs.procps}/bin/pkill --full --uid nolight %t/vicinae/extension-manager.js";
      Restart = "on-failure";
      RestartSec = 1;
      KillMode = "process";
    };

    Install.WantedBy = [ "graphical-session.target" ];
  };
}
