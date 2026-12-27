{ lib, pkgs, ... }:

# T3 and Claude Code live in ~/.local and update themselves.
let
  home = "/home/node";

  # The shims in /etc/t3/agent-bin come first so every thread runs in agents.slice (resources.nix).
  path = lib.concatStringsSep ":" [
    "/etc/t3/agent-bin"
    "${home}/.local/bin"
    "${home}/.cargo/bin"
    "${home}/.bun/bin"
    "${home}/.nix-profile/bin"
    "/etc/profiles/per-user/node/bin"
    "/run/wrappers/bin"
    "/run/current-system/sw/bin"
  ];

  # On the home volume, so the version outlives restarts and redeploys. Overrides T3_CHANNEL.
  channelFile = "${home}/.config/t3/channel";

  # Keeps the installed version when the registry is unreachable.
  install = pkgs.writeShellScript "t3-install" ''
    set -u
    channel=$(cat ${channelFile} 2>/dev/null || true)
    want=$(npm view "t3@''${channel:-''${T3_CHANNEL:-latest}}" version 2>/dev/null || true)
    have=$(t3 --version 2>/dev/null | sed 's/^t3 v//' || true)
    if [ -n "$want" ] && [ "$want" != "$have" ]; then
      npm install -g "t3@$want" || [ -n "$have" ]
    elif [ -z "$have" ]; then
      echo "t3: no version installed and the registry is unreachable" >&2
      exit 1
    fi
    [ -x ${home}/.local/bin/claude ] || npm install -g @anthropic-ai/claude-code || true
  '';

  # Pins a version, or the current release of a dist-tag (nightly by default), and restarts T3.
  # The restart interrupts every running thread.
  update = pkgs.writeShellScriptBin "t3-update" ''
    set -euo pipefail
    version=$(npm view "t3@''${1:-nightly}" version)
    if [ -z "$version" ]; then
      echo "t3-update: no such version: ''${1:-nightly}" >&2
      exit 1
    fi
    mkdir -p "$(dirname ${channelFile})"
    echo "$version" > ${channelFile}
    echo "restarting T3 on $version"
    sudo systemctl restart --no-block t3.service
  '';
in
{
  environment.systemPackages = [ update ];

  systemd.services.t3 = {
    description = "T3 Code server";
    wantedBy = [ "multi-user.target" ];
    wants = [ "network-online.target" ];
    after = [
      "network-online.target"
      "nix-daemon.socket"
      "home-manager-node.service"
    ];

    # Keeps the thread that runs nrs alive.
    restartIfChanged = false;

    path = lib.mkForce [ ];
    environment = {
      PATH = lib.mkForce path;
      HOME = home;
      USER = "node";
      SHELL = "/run/current-system/sw/bin/fish";
      LANG = "en_US.UTF-8";
      T3CODE_HOME = "${home}/.t3";
      NPM_CONFIG_PREFIX = "${home}/.local";
      NIX_PATH = "nixpkgs=flake:nixpkgs";
      RBUILD_HOST = "buildbox";
      RBUILD_MODE = "plain";
    };

    serviceConfig = {
      User = "node";
      Group = "node";
      WorkingDirectory = "${home}/projects";
      # Coolify's variables arrive as the container's environment.
      PassEnvironment = [
        "T3_CHANNEL"
        "CLAUDE_CODE_OAUTH_TOKEN"
        "ANTHROPIC_API_KEY"
        "OPENAI_API_KEY"
      ];
      ExecStartPre = install;
      ExecStart = "${home}/.local/bin/t3 serve --host 0.0.0.0 --port 3773 --no-browser";
      Restart = "always";
      RestartSec = 5;
      TimeoutStartSec = "10min";
      LimitNOFILE = 1048576;
      TasksMax = "infinity";
    };
  };
}
