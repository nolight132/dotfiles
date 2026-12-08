{ config, lib, ... }:

let
  secret = config.sops.placeholder;
in
{
  sops.secrets = {
    "ssh/mac/hostname" = { };
    "ssh/vps/hostname" = { };
    "ssh/vps/port" = { };
  };

  sops.templates."ssh-hosts".content = ''
    Host mac
        HostName ${secret."ssh/mac/hostname"}

    Host vps
        HostName ${secret."ssh/vps/hostname"}
        Port ${secret."ssh/vps/port"}
  '';

  programs.ssh = {
    enable = true;
    enableDefaultConfig = false;

    includes = [ config.sops.templates."ssh-hosts".path ];

    settings = {
      mac.user = "nolight";
      vps.user = "nolight";
    };
  };

  # T3 Code runs in a bubblewrap user namespace where root-owned store paths show up as owned by
  # nobody, and ssh rejects a config with that owner. A copy owned by nolight works everywhere.
  home.file.".ssh/config".enable = false;

  home.activation.sshConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run rm -f "$HOME/.ssh/config"
    run install -m 600 ${config.home.file.".ssh/config".source} "$HOME/.ssh/config"
  '';
}
