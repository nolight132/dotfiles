{ config, pkgs, ... }:

# Keeps t3 serve alive whatever its threads do. Every agent CLI runs in agents.slice of node's user
# manager, away from t3.service, so a thread that fills its memory, pids or CPU stalls or dies alone.
# The container has no memory cap. t3-guard and earlyoom on the host (vps/) keep it alive. See the
# Resources section of README.md.
let
  systemd = config.systemd.package;
  agentsSlice = "/sys/fs/cgroup/user.slice/user-1000.slice/user@1000.service/agents.slice";

  # Runs the agent CLI it is named after in its own scope under agents.slice. t3.service finds it
  # first in PATH, so every thread T3 starts lands there along with all its tool processes.
  agentShim = pkgs.writeShellScript "t3-agent-shim" ''
    name=''${0##*/}
    real=
    IFS=: read -ra dirs <<<"$PATH"
    for dir in "''${dirs[@]}"; do
      [ "$dir" = /etc/t3/agent-bin ] && continue
      if [ -x "$dir/$name" ] && [ ! -d "$dir/$name" ]; then
        real=$dir/$name
        break
      fi
    done
    if [ -z "$real" ]; then
      echo "$name: not found in PATH" >&2
      exit 127
    fi
    echo 500 >/proc/self/oom_score_adj 2>/dev/null || true
    export XDG_RUNTIME_DIR=''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}
    if [ -S "$XDG_RUNTIME_DIR/bus" ]; then
      exec ${systemd}/bin/systemd-run --user --scope --quiet --collect --slice=agents.slice \
        -p OOMPolicy=continue -p MemoryMax=9G -p MemorySwapMax=0 -- "$real" "$@"
    fi
    exec "$real" "$@"
  '';

  # Waits in the heavy queue for 8 GB of free host memory, then starts rust-analyzer in
  # agents-lsp.slice. It shadows the rustup proxy in ~/.cargo/bin.
  rustAnalyzer = pkgs.writeShellScript "rust-analyzer" ''
    real=/home/node/.cargo/bin/rust-analyzer
    ${memWait}/bin/t3-mem-wait 8 600 heavy >/dev/null || true
    export XDG_RUNTIME_DIR=''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}
    if [ -S "$XDG_RUNTIME_DIR/bus" ]; then
      exec ${systemd}/bin/systemd-run --user --scope --quiet --collect \
        --slice=agents-lsp.slice -- "$real" "$@"
    fi
    exec "$real" "$@"
  '';

  # Moves every process that is not T3's own binary out of t3.service into agent-strays.service.
  # It catches what the shims cannot, such as the Antigravity provider and its tools.
  sweep = pkgs.writeShellApplication {
    name = "t3-agent-sweep";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.util-linux
      systemd
    ];
    text = ''
      src=/sys/fs/cgroup/system.slice/t3.service/cgroup.procs
      dest=${agentsSlice}/agent-strays.service/cgroup.procs
      while sleep 5; do
        [ -r "$src" ] || continue
        if [ ! -w "$dest" ]; then
          systemctl --user --machine=node@.host start agent-strays.service || true
          continue
        fi
        main=$(systemctl show -p MainPID --value t3.service)
        while read -r pid; do
          [ "$pid" = "$main" ] && continue
          exe=$(readlink "/proc/$pid/exe" 2>/dev/null) || continue
          case $exe in
            /home/node/.t3/runtime/*) continue ;;
          esac
          echo "$pid" >"$dest" 2>/dev/null || continue
          adj=$(cat "/proc/$pid/oom_score_adj" 2>/dev/null) || continue
          if [ "$adj" -lt 500 ]; then
            choom -n 500 -p "$pid" >/dev/null 2>&1 || true
          fi
        done <"$src"
      done
    '';
  };

  # Blocks until the VPS has NEED gigabytes of memory free and is not stalling on it, agents.slice has
  # 512 pids to spare, or TIMEOUT seconds pass. The container has no memory cap, so /proc/meminfo and
  # /proc/pressure describe the whole VPS, sleebu's container included. Heavy jobs wait in one queue
  # in arrival order. One that had to wait for memory keeps the queue closed for 20 more seconds so it
  # can take its memory before the next one checks. Prints the seconds it waited, or nothing if the
  # memory was there right away.
  memWait = pkgs.writeShellApplication {
    name = "t3-mem-wait";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.util-linux
    ];
    text = ''
      need=$((''${1:-4} << 20))
      timeout=''${2:-1800}
      queue=''${3:-light}
      slice=${agentsSlice}
      deadline=$((SECONDS + timeout))
      start=$SECONDS

      healthy() {
        local avail psi pmax pcur
        avail=$(awk '$1 == "MemAvailable:" { print $2 }' /proc/meminfo)
        psi=$(awk -F '[ =.]' '/^some/ { print $3 }' /proc/pressure/memory)
        ((avail >= need && psi < 25)) || return 1
        [ -r "$slice/pids.max" ] || return 0
        pmax=$(<"$slice/pids.max")
        pcur=$(<"$slice/pids.current")
        [ "$pmax" = max ] || ((pmax - pcur >= 512))
      }

      if [ "$queue" = heavy ]; then
        exec 9>"''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/t3-admit.lock"
        flock -n 9 || flock -w "$timeout" 9 || exit 0
      fi
      healthy && exit 0
      until healthy || ((SECONDS >= deadline)); do
        sleep 5
      done
      echo $((SECONDS - start + 1))
      if [ "$queue" = heavy ]; then
        sleep 20 >/dev/null 2>&1 &
      fi
    '';
  };

  # A PreToolUse hook for Bash. A build, install, test run, dev server, emulator or GUI run waits in
  # the heavy queue for 10 GB of free memory on the VPS, any other command for 4 GB. Either gives up
  # after 30 minutes and runs anyway.
  admit = pkgs.writeShellApplication {
    name = "t3-admit";
    runtimeInputs = [ pkgs.jq ];
    text = ''
      cmd=$(jq -r '.tool_input.command // ""' 2>/dev/null) || cmd=
      w='(^|[^[:alnum:]_./-])'
      tools='cargo|rustc|rbuild|make|cmake|ninja|meson|zig|gradle|gradlew|mvn|nrs|nixos-rebuild|docker|java|gui|desk|vite|tsc|jest|vitest|playwright'
      subs='go (build|test|run|vet)|nix (build|develop|flake check|shell)|(npm|pnpm|yarn|bun|npx|bunx) (install|i|ci|add|run|build|test|dev|start|exec|x)|next (build|dev|start)|firebase emulators|gcloud .*emulators'
      heavy="$w($tools|$subs)([^[:alnum:]_-]|$)"
      if [[ $cmd =~ $heavy ]]; then
        waited=$(${memWait}/bin/t3-mem-wait 10 1800 heavy) || waited=
      else
        waited=$(${memWait}/bin/t3-mem-wait 4 1800 light) || waited=
      fi
      if [ -n "$waited" ]; then
        printf '{"systemMessage":"Waited %ss in the T3 queue for memory"}\n' "$waited"
      fi
    '';
  };
in
{
  environment.etc = {
    "t3/agent-bin/claude".source = agentShim;
    "t3/agent-bin/codex".source = agentShim;
    "t3/agent-bin/opencode".source = agentShim;

    "claude-code/managed-settings.json".text = builtins.toJSON {
      hooks.PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type = "command";
              command = "${admit}/bin/t3-admit";
              timeout = 3600;
            }
          ];
        }
      ];
    };
  };

  # The slice takes whatever memory the VPS has free and stays within the container's 8192 pids.
  # Nothing in it may swap, so when the VPS runs out earlyoom on the host or the kernel kills its
  # largest process (OOM score +500) instead of stalling, and oomd kills the thread that thrashes.
  # t3-admit queues new work before it gets that far.
  systemd.user.slices.agents = {
    description = "Agent threads of T3";
    sliceConfig = {
      MemorySwapMax = 0;
      TasksMax = 6144;
      CPUWeight = 50;
      IOWeight = 50;
      ManagedOOMMemoryPressure = "kill";
      ManagedOOMMemoryPressureLimit = "50%";
      ManagedOOMMemoryPressureDurationSec = "20s";
    };
  };

  # Each Sonora worktree's rust-analyzer grows to 4 to 6 GB. Past the cap the kernel kills the
  # largest one, and its flycheck rustc children count toward the cap too.
  systemd.user.slices.agents-lsp = {
    description = "Language servers of agent threads";
    sliceConfig = {
      MemoryMax = "6G";
      MemorySwapMax = 0;
    };
  };

  # Holds the processes t3-agent-sweep moves out of t3.service. Restarting it would kill them, so
  # a switch leaves it running and a stop ends only the sleep.
  systemd.user.services.agent-strays = {
    description = "Agent processes moved out of t3.service";
    wantedBy = [ "default.target" ];
    restartIfChanged = false;
    serviceConfig = {
      ExecStart = "${pkgs.coreutils}/bin/sleep infinity";
      Slice = "agents.slice";
      KillMode = "process";
      OOMPolicy = "continue";
      MemoryMax = "9G";
      MemorySwapMax = 0;
      Restart = "always";
    };
  };

  systemd.services.t3-agent-sweep = {
    description = "Move agent processes out of t3.service";
    wantedBy = [ "multi-user.target" ];
    after = [ "t3.service" ];
    serviceConfig = {
      ExecStart = "${sweep}/bin/t3-agent-sweep";
      Restart = "always";
      RestartSec = 5;
    };
  };

  # A memory floor holds only if every parent cgroup has one as well. t3-guard on the host gives the
  # container 2 GB, and this passes it on to t3.service.
  systemd.slices.system = {
    overrideStrategy = "asDropin";
    sliceConfig.MemoryMin = "2G";
  };

  # t3 serve keeps its memory under any pressure from the agents and wins the CPU when they
  # saturate it. OOMPolicy keeps the service running after a kill inside it, and Restart in
  # t3code.nix brings t3 serve back if it is the one that died.
  systemd.services.t3.serviceConfig = {
    MemoryMin = "1536M";
    MemoryMax = "4G";
    MemorySwapMax = 0;
    OOMPolicy = "continue";
    OOMScoreAdjust = -500;
    CPUWeight = 1000;
    IOWeight = 1000;
  };

  # A big build in nrs gets killed instead of taking the container down.
  systemd.services.nix-daemon.serviceConfig = {
    MemoryMax = "4G";
    MemorySwapMax = 0;
    OOMPolicy = "continue";
  };

  home-manager.users.node.home.file.".local/bin/rust-analyzer".source = rustAnalyzer;
}
