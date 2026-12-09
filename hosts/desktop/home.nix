{ ... }:

{
  imports = [
    ../../home/common
    ../../home/workstation
    ../../home/linux
  ];

  programs.fish = {
    shellAliases.files = "nautilus .";

    functions = {
      docker = ''
        if not systemctl is-active --quiet docker.service
            systemctl is-active --quiet docker.socket
            or sudo systemctl start docker.socket
        end

        command docker $argv
      '';

      # Asks for the sudo password up front and keeps the ticket fresh while nh runs,
      # so the activation step at the end does not stop and wait for a password.
      nrs = ''
        sudo -v
        or return

        sh -c 'sleep 50; while pgrep -xu "$1" nh >/dev/null && sudo -n -v 2>/dev/null; do sleep 50; done' _ (id -u) &
        set -l keepalive $last_pid
        disown $keepalive

        nh os switch ~/Dotfiles -H desktop $argv
        set -l nh_status $status
        kill $keepalive 2>/dev/null
        test $nh_status -eq 0
        or return $nh_status

        systemctl --user daemon-reload
        systemctl --user restart vicinae.service
      '';
    };
  };

  home.stateVersion = "26.05";
}
