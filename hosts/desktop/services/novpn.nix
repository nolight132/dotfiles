{ pkgs, ... }:

let
  mark = "0x6e76";

  # Runs a command with novpn as its primary group, which is what the nftables rules below match on.
  # sg asks no password because the user is a member of the group.
  novpn = pkgs.writeShellApplication {
    name = "novpn";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      if [ "$#" -eq 0 ]; then
        echo "usage: novpn <command> [args...]" >&2
        exit 2
      fi
      if [ "$(id -gn)" = novpn ]; then
        exec "$@"
      fi
      exec /run/wrappers/bin/sg novpn -c "exec ''${*@Q}"
    '';
  };

  # Marks IPv4 traffic from novpn processes so the routing rule sends it through the main table,
  # and masquerades it because the kernel picked the VPN address as its source before the mark.
  # Tailscale and loopback traffic is left alone. IPv6 is refused outright since only the VPN
  # carries it, so the app falls back to IPv4 at once instead of waiting for a timeout.
  ruleset = pkgs.writeText "novpn.nft" ''
    table inet novpn
    delete table inet novpn

    table inet novpn {
      chain route {
        type route hook output priority mangle; policy accept;
        meta nfproto ipv4 meta skgid novpn ip daddr != { 127.0.0.0/8, 100.64.0.0/10 } meta mark set ${mark}
      }

      chain filter {
        type filter hook output priority filter; policy accept;
        meta nfproto ipv6 meta skgid novpn ip6 daddr != { ::1, fe80::/10, fd7a:115c:a1e0::/48 } reject with icmpx admin-prohibited
      }

      chain nat {
        type nat hook postrouting priority srcnat; policy accept;
        meta mark ${mark} oifname != { "lo", "tailscale0" } masquerade
      }
    }
  '';
in
{
  users.groups.novpn.members = [ "nolight" ];

  environment.systemPackages = [ novpn ];

  # Priority 30000 sits after Tailscale's rules and before the 31024 and 31025 rules that
  # NetworkManager adds for Proton VPN's WireGuard tunnel.
  systemd.services.novpn = {
    description = "Route the novpn group around the VPN";
    wantedBy = [ "multi-user.target" ];
    before = [ "network-pre.target" ];
    wants = [ "network-pre.target" ];
    path = [
      pkgs.iproute2
      pkgs.nftables
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      nft -f ${ruleset}
      ip -4 rule del priority 30000 2>/dev/null || true
      ip -4 rule add priority 30000 fwmark ${mark} lookup main
    '';
    preStop = ''
      ip -4 rule del priority 30000 2>/dev/null || true
      nft delete table inet novpn 2>/dev/null || true
    '';
  };
}
