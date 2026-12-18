{ config, pkgs, ... }:

# Keeps t3 serve alive whatever its threads do. Every agent CLI runs in agents.slice of node's user
# manager, away from t3.service, so a thread that fills its memory, pids or CPU stalls or dies alone.
# See the Resources section of README.md.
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

  # Starts rust-analyzer in agents-lsp.slice. It shadows the rustup proxy in ~/.cargo/bin.
  rustAnalyzer = pkgs.writeShellScript "rust-analyzer" ''
    real=/home/node/.cargo/bin/rust-analyzer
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

  # A PreToolUse hook for Bash. While agents.slice is short of memory or pids it holds the command
  # back, and the waiting threads go through one at a time in arrival order. It gives up after
  # 30 minutes and lets the command run.
  admit = pkgs.writeShellApplication {
    name = "t3-admit";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.gawk
      pkgs.util-linux
    ];
    text = ''
      slice=${agentsSlice}
      min_free=$((3 << 30))
      min_pids=512
      max_psi=25
      deadline=$((SECONDS + 1800))
      cat >/dev/null
      [ -r "$slice/memory.max" ] || exit 0

      healthy() {
        local max cur inactive psi pmax pcur
        max=$(<"$slice/memory.max")
        cur=$(<"$slice/memory.current")
        inactive=$(awk '$1 == "inactive_file" { print $2 }' "$slice/memory.stat")
        psi=$(awk -F '[ =.]' '/^some/ { print $3 }' "$slice/memory.pressure")
        pmax=$(<"$slice/pids.max")
        pcur=$(<"$slice/pids.current")
        if [ "$max" != max ] && ((max - (cur - inactive) < min_free)); then
          return 1
        fi
        if [ "$pmax" != max ] && ((pmax - pcur < min_pids)); then
          return 1
        fi
        ((psi < max_psi))
      }

      exec 9>"''${XDG_RUNTIME_DIR:-/run/user/$(id -u)}/t3-admit.lock"
      if flock -n 9; then
        healthy && exit 0
      else
        flock -w 1800 9 || exit 0
      fi
      start=$SECONDS
      until healthy || ((SECONDS >= deadline)); do
        sleep 5
      done
      # Lets the admitted command take its memory before the next thread in line checks.
      sleep 5
      printf '{"systemMessage":"Waited %ds in the T3 queue for memory"}\n' $((SECONDS - start))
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

  # Together with t3.service this stays within the container's 16 GB and 8192 pids. Without swap
  # the kernel kills the largest process at the cap instead of swapping into a stall, and oomd kills
  # the thread that thrashes below it.
  systemd.user.slices.agents = {
    description = "Agent threads of T3";
    sliceConfig = {
      MemoryMax = "12G";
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
