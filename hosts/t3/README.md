# t3

The T3 Code server on the VPS (`t3.nolight.dev`, Coolify app `anprczqbuenbjsssllk0zzps`). It is
NixOS booted by systemd in a privileged Docker container. Coolify builds it from `master` of
`git.nolight.dev/nolight/dotfiles` with the `Dockerfile` here.

Only `/home/node` is a volume (`anprczqbuenbjsssllk0zzps-t3code-home`). It holds T3's state, the
projects, the ssh keys, the gh login and the npm installs of T3 and Claude Code. The store
comes from the image, so `nix profile` installs and devShell caches are gone after a redeploy, and
lasting tools belong in `packages.nix`.

## Changes

Push to `master`, pull in `~/Dotfiles` in the container and run `nrs`. It switches in place without
restarting `t3.service`, and the generation survives a container restart.

A redeploy builds the whole image from nothing, which takes 10 minutes or more, and replaces that
generation with a fresh build of `master`. Only changes to the `Dockerfile` or the Coolify settings
need it:
`ssh vps '~/bin/coolify-api POST "/api/v1/deploy?uuid=anprczqbuenbjsssllk0zzps"'`. A redeploy
restarts every T3 thread, so check first that none is running.

## T3 version

`t3-update` in the container installs the newest nightly and restarts `t3.service`, without a
redeploy. `t3-update latest` or `t3-update 0.1.18` picks another release. It interrupts the running
threads too.

The version is kept in `~/.config/t3/channel` on the home volume, so container restarts and
redeploys keep it. `T3_CHANNEL` in Coolify counts only while that file is missing.

## Coolify

`applications.dockerfile` is a copy of the `Dockerfile`. The custom Docker options are

```
--privileged --tmpfs /run --tmpfs /run/lock --shm-size=2g --hostname vps --add-host=host.docker.internal:host-gateway
```

## Resources

The container has no memory cap, 4 CPUs and 8192 pids. It shares the VPS (62 GB, 8 GB swap) with
sleebu's T3 container (`t3code-sleebu`, also uncapped) and the other Coolify apps. Until
2026-12-19 it had 16 GB, and when that filled up the kernel paged out the code of `t3 serve` along
with everything else, so t3.nolight.dev stopped answering.

On the host, the files in `vps/` keep both T3 containers alive. `t3-guard`
(`/usr/local/sbin/t3-guard`, apps listed in `/etc/default/t3-guard`) runs every 10 seconds. It
lifts any memory cap Docker sets, gives each container 2 GB that reclaim cannot take (host
`system.slice` has 4 GB for that), sets the container init to an OOM score of -1000 and T3's own
binaries to -900, and in sleebu's container, which has no systemd, sets everything else to +500.
earlyoom (`/etc/default/earlyoom`) kills the process with the highest OOM score once less than 6% of
host RAM is free, so agent processes of either container die before anything else is touched.
Coolify stores no memory limit for either app. Install or update the host files by copying them
over and restarting `t3-guard`.

Inside this container `resources.nix` keeps `t3 serve` apart from its threads. T3 finds the agent
CLIs (`claude`, `codex`, `opencode`) in `/etc/t3/agent-bin` first. These shims start each thread in
its own scope in `agents.slice` of node's user manager, away from `t3.service`. A thread and every
tool it runs count against its scope (9 GB). The slice has no memory cap, 6144 pids and low CPU and
IO weight. Nothing there may swap, so the kernel or earlyoom kills the largest process instead of
stalling, and systemd-oomd kills a thread that thrashes. rust-analyzer runs in `agents-lsp.slice`
inside it (6 GB). `t3-agent-sweep` moves anything else that starts in `t3.service`, such as
Antigravity and its tools, into `agent-strays.service` every 5 seconds. A moved process leaves the
memory it already had charged to `t3.service`.

`t3.service` then holds only T3's own binaries. It keeps 1.5 GB that no pressure can reclaim
(`system.slice` passes on 2 GB from the host), wins the CPU and IO, has an OOM score of -500 against
+500 for agent processes, and is capped at 4 GB. `OOMPolicy=continue` keeps the service running
after a kill inside it, and `Restart=always` brings `t3 serve` back if it died itself. `nix-daemon`
is capped at 4 GB.

The `t3-admit` PreToolUse hook in `/etc/claude-code/managed-settings.json` queues the Bash commands
of every Claude thread by the free memory of the whole VPS. A build, install, test run, dev server,
emulator or GUI run waits for 10 GB in one queue in arrival order, any other command for 4 GB, and
both wait while a quarter of the time stalls on memory or `agents.slice` has fewer than 512 pids
left. rust-analyzer waits in the same queue for 8 GB before it starts. After 30 minutes (10 for
rust-analyzer) a command runs anyway.

Check them with `systemctl --user status agents.slice`, `systemctl status t3.service` and `oomctl`
here, and `systemctl status t3-guard earlyoom` on the host. A new PATH for `t3.service` takes effect
only when it restarts, and `systemctl set-property` drop-ins in `/run/systemd/system.control`
outlive a switch. Until the restart the sweeper catches the threads.
