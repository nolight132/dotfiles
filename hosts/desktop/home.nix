{ ... }:

{
  imports = [
    ../../home/common
    ../../home/workstation
    ../../home/linux
  ];

  programs.git.signing = {
    format = "ssh";
    key = "~/.ssh/id_ed25519.pub";
    signByDefault = true;
  };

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

      # Builds the system under nom as the user, then sets the system profile and switches to it.
      # The sudo password is asked up front and the ticket kept fresh while nom runs, so the
      # switch at the end does not stop and wait for a password.
      nrs = ''
        sudo -v
        or return

        sh -c 'sleep 50; while pgrep -xu "$1" nom >/dev/null && sudo -n -v 2>/dev/null; do sleep 50; done' _ (id -u) &
        set -l keepalive $last_pid
        disown $keepalive

        set -l system (nom build --no-link --print-out-paths ~/Dotfiles#nixosConfigurations.desktop.config.system.build.toplevel $argv)
        set -l build_status $status
        kill $keepalive 2>/dev/null
        test $build_status -eq 0
        or return $build_status

        sudo nix-env --profile /nix/var/nix/profiles/system --set $system
        and sudo systemd-run --wait --pipe --collect --quiet --service-type=exec \
            --unit=nixos-rebuild-switch-to-configuration -- $system/bin/switch-to-configuration switch
        or return

        systemctl --user daemon-reload
        systemctl --user restart vicinae.service
      '';
    };
  };

  home.stateVersion = "26.05";
}
