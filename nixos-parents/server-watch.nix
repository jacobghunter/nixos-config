{ lib, pkgs, ... }:

# Off-site dead-man check for nixos-server. Its own ntfy alerts (smartd,
# scrutiny, backups) can't fire when the box is frozen or the house has lost
# power/internet, so this Pi - at a different house, over Tailscale - checks
# Jellyfin's /health every 5 minutes and pushes to the same ntfy topic.
#
# Manual step, once: copy the server's /etc/ntfy.env here (root-only), e.g.
# from nixos-server:
#   sudo cat /etc/ntfy.env | ssh nixos-parents 'sudo install -m600 /dev/stdin /etc/ntfy.env'
let
  # nixos-server's Tailscale address (stable per node; MagicDNS would add a
  # dependency on this Pi's DNS being right).
  server = "100.106.109.16";

  # Alert after 2 failed checks in a row (~10 min, rides out a reboot or a
  # watchdog reset), repeat every 6h while it stays down, and say when it's back.
  alertAfter = 2;
  repeatEvery = 72;

  check = pkgs.writeShellScript "server-watch" ''
    set -u
    . /etc/ntfy.env
    state=/var/lib/server-watch/failures

    notify() { # title priority tags message
      ${lib.getExe pkgs.curl} -fsS --retry 3 -o /dev/null \
        -H "Title: $1" -H "Priority: $2" -H "Tags: $3" -d "$4" "$NTFY_URL"
    }

    if ${lib.getExe pkgs.curl} -fsS -m 20 --retry 2 --retry-delay 15 \
        http://${server}:8096/health | grep -q Healthy; then
      n=$(cat "$state" 2>/dev/null || echo 0)
      rm -f "$state"
      if [ "$n" -ge ${toString alertAfter} ]; then
        notify "nixos-server is back" default white_check_mark \
          "Jellyfin healthy again after $n failed checks (~$((n * 5)) min)."
      fi
      exit 0
    fi

    n=$(( $(cat "$state" 2>/dev/null || echo 0) + 1 ))
    echo "$n" > "$state"
    if [ "$n" -eq ${toString alertAfter} ] || [ $(( n % ${toString repeatEvery} )) -eq 0 ]; then
      # Tells "Jellyfin died" (ssh in, restart it) apart from "box/house
      # unreachable" (watchdog should reset it; else ssh nixos-pihole and
      # wake-server, or power-cycle the plug).
      if ${pkgs.tailscale}/bin/tailscale ping -c 1 --timeout 10s ${server} >/dev/null 2>&1; then
        why="Host answers on Tailscale, Jellyfin doesn't - ssh nixos-server, systemctl status jellyfin."
      else
        why="Host unreachable on Tailscale (frozen, off, or home internet/power down). Try: ssh nixos-pihole wake-server."
      fi
      notify "nixos-server DOWN" high rotating_light "$why (failed $n checks)"
    fi
  '';
in
{
  systemd.services.server-watch = {
    description = "Check nixos-server's Jellyfin from off-site, alert via ntfy";
    after = [ "tailscaled.service" ];
    unitConfig.ConditionPathExists = "/etc/ntfy.env";
    serviceConfig = {
      Type = "oneshot";
      ExecStart = check;
      StateDirectory = "server-watch";
    };
  };

  systemd.timers.server-watch = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "5min";
      OnUnitActiveSec = "5min";
    };
  };
}
