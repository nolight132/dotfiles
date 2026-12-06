{ config, pkgs, ... }:

# A full container stalls every process in it on page-ins, t3 serve included, and t3.nolight.dev
# goes down with it. These caps make the kernel kill the process that overran instead.
let
  # Starts rust-analyzer in lsp.slice of node's user manager. It shadows the rustup proxy in
  # ~/.cargo/bin, which the Claude LSP plugin would otherwise run inside t3.service.
  rustAnalyzer = pkgs.writeShellScript "rust-analyzer" ''
    real=/home/node/.cargo/bin/rust-analyzer
    export XDG_RUNTIME_DIR=''${XDG_RUNTIME_DIR:-/run/user/$(${pkgs.coreutils}/bin/id -u)}
    if [ -S "$XDG_RUNTIME_DIR/bus" ]; then
      exec ${config.systemd.package}/bin/systemd-run --user --scope --quiet --collect \
        --slice=lsp.slice -- "$real" "$@"
    fi
    exec "$real" "$@"
  '';
in
{
  # Each Sonora worktree's rust-analyzer grows to 4 to 6 GB. Past the cap the kernel kills the
  # largest one, and its flycheck rustc children count toward the cap too.
  systemd.user.slices.lsp = {
    description = "Language servers of agent threads";
    sliceConfig = {
      MemoryMax = "6G";
      MemorySwapMax = 0;
    };
  };

  # Together with lsp.slice this stays within the container's 16 GB. Without swap the kernel kills
  # the largest process in the service right away instead of swapping the container into a stall.
  # OOMPolicy keeps the service running after that kill. The default stops the whole unit, which
  # takes t3 serve and every thread down with the tool that overran.
  systemd.services.t3.serviceConfig = {
    MemoryMax = "10G";
    MemorySwapMax = 0;
    OOMPolicy = "continue";
  };

  home-manager.users.node.home.file.".local/bin/rust-analyzer".source = rustAnalyzer;
}
