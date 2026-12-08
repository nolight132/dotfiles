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

      nrs = ''
        nh os switch ~/Dotfiles -H desktop $argv
        or return

        systemctl --user daemon-reload
        systemctl --user restart vicinae.service
      '';
    };
  };

  home.stateVersion = "26.05";
}
