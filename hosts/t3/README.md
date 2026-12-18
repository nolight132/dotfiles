# t3

The T3 Code server on the VPS (`t3.nolight.dev`, Coolify app `anprczqbuenbjsssllk0zzps`). It is
NixOS booted by systemd in a privileged Docker container. Coolify builds it from `master` of
`git.nolight.dev/nolight/dotfiles` with the `Dockerfile` here.

Only `/home/node` is a volume (`anprczqbuenbjsssllk0zzps-t3code-home`). It holds T3's state, the
projects, the ssh keys, the gh login and the npm installs of T3 and Claude Code. The store
comes from the image, so `nix profile` installs and devShell caches are gone after a redeploy, and
lasting tools belong in `packages.nix`.

## Changes

Push to `master` and redeploy:
`ssh vps '~/bin/coolify-api POST "/api/v1/deploy?uuid=anprczqbuenbjsssllk0zzps"'`. A redeploy
restarts every T3 thread, so check first that none is running.

`nrs` in the container switches in place without restarting `t3.service`. A container restart
keeps that generation, a redeploy drops it.

The T3 version follows `T3_CHANNEL` in Coolify.

## Coolify

`applications.dockerfile` is a copy of the `Dockerfile`. The custom Docker options are

```
--privileged --tmpfs /run --tmpfs /run/lock --shm-size=2g --hostname vps --add-host=host.docker.internal:host-gateway
```

## Resources

The container has 16 GB, 4 CPUs and 8192 pids. `resources.nix` keeps `t3 serve` alive whatever its
threads do. Until 2026-12-18 every thread ran inside `t3.service`, and when that filled up the
kernel paged out the code of `t3 serve` along with everything else.

T3 finds the agent CLIs (`claude`, `codex`, `opencode`) in `/etc/t3/agent-bin` first. These shims
start each thread in its own scope in `agents.slice` of node's user manager, away from `t3.service`.
A thread and every tool it runs count against its scope (9 GB) and the slice (12 GB, 6144 pids, low
CPU and IO weight). Nothing there may swap, so the kernel kills the largest process at a cap instead
of stalling, and systemd-oomd kills a thread that thrashes below it. rust-analyzer runs in
`agents-lsp.slice` inside it (6 GB). `t3-agent-sweep` moves anything else that starts in
`t3.service`, such as Antigravity and its tools, into `agent-strays.service` every 5 seconds.

`t3.service` then holds only T3's own binaries. It keeps 1.5 GB that no pressure can reclaim, wins
the CPU and IO, has an OOM score of -500 against +500 for agent processes, and is capped at 4 GB.
`OOMPolicy=continue` keeps the service running after a kill inside it, and `Restart=always` brings
`t3 serve` back if it died itself. `nix-daemon` is capped at 4 GB.

When `agents.slice` has less than 3 GB or 512 pids free, or a quarter of its time stalls on memory,
the `t3-admit` PreToolUse hook in `/etc/claude-code/managed-settings.json` holds back every Bash
command of every Claude thread. The waiting threads go through one by one in arrival order, and
after 30 minutes a command runs anyway.

Check them with `systemctl --user status agents.slice`, `systemctl status t3.service` and `oomctl`.
A new PATH for `t3.service` takes effect only when it restarts. Until then the sweeper catches the
threads.
