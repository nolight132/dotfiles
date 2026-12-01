{
  config,
  lib,
  pkgs,
  ...
}:

# Keeps the private nolight132/agents repo checked out in ~/Projects/agents and in sync. A switch
# clones it when it is missing, and every switch plus a timer every 15 minutes runs its
# bin/agents-sync, which fast-forwards a clean checkout and relinks the Claude Code, Codex, OpenCode
# and Antigravity configuration. Nothing here commits or pushes. A failure only prints a warning, so
# a missing GitHub login never blocks a switch.
let
  dir = "${config.home.homeDirectory}/Projects/agents";
  path = lib.makeBinPath [
    pkgs.coreutils
    pkgs.findutils
    pkgs.gnused
    pkgs.util-linux
    pkgs.git
    pkgs.gh
  ];
  sync = pkgs.writeShellScript "agents-sync" ''
    export PATH=${path}:$PATH
    [ -x ${dir}/bin/agents-sync ] || exit 0
    exec ${dir}/bin/agents-sync
  '';
in
{
  home.activation.agents = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    export PATH=${path}:$PATH
    if [ ! -d ${dir}/.git ]; then
      run git clone -q https://github.com/nolight132/agents.git ${dir} \
        || echo "agents: cannot clone nolight132/agents, run gh auth login and switch again" >&2
    fi
    if [ -x ${dir}/bin/agents-sync ]; then
      run ${dir}/bin/agents-sync || echo "agents: agents-sync failed" >&2
    fi
  '';

  systemd.user.services.agents-sync = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    Unit.Description = "Fast-forward and relink the agents checkout";
    Service = {
      Type = "oneshot";
      ExecStart = "${sync}";
    };
  };

  systemd.user.timers.agents-sync = lib.mkIf pkgs.stdenv.hostPlatform.isLinux {
    Unit.Description = "Sync the agents checkout every 15 minutes";
    Timer = {
      OnBootSec = "2min";
      OnUnitActiveSec = "15min";
    };
    Install.WantedBy = [ "timers.target" ];
  };

  launchd.agents.agents-sync = lib.mkIf pkgs.stdenv.hostPlatform.isDarwin {
    enable = true;
    config = {
      ProgramArguments = [ "${sync}" ];
      StartInterval = 900;
      RunAtLoad = true;
    };
  };
}
