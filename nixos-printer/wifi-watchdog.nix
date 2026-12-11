# The Pi 3B's onboard wifi (BCM43430, brcmfmac) can wedge silently: on
# 2026-12-08 it stopped passing traffic ~6 minutes into a closure copy from
# nixos-server and stayed dead for two days. wpa_supplicant never logged a
# disconnect, so nothing reconnected, and the box - wifi-only, headless - was
# unreachable until someone power-cycled it. Klipper kept running locally the
# whole time.
#
# This keeps wifi power-saving off (a common trigger for this chip stalling)
# and pings the default gateway every minute. Consecutive failures escalate:
#   3 min  - restart wpa_supplicant
#   6 min  - reload the brcmfmac driver (resets the chip's firmware)
#   15 min - reboot, but only once uptime is past 30 min (so a router that is
#            down for hours costs a reboot every ~30 min, not a boot loop) and
#            only if moonraker confirms the printer isn't printing or paused.
# The weekly router reboot (Sundays ~05:00) is down for about a minute, well
# under the first step.
{ pkgs, ... }:

let
  iface = "wlan0";

  watchdog = pkgs.writeShellApplication {
    name = "wifi-watchdog";
    runtimeInputs = with pkgs; [
      coreutils
      curl
      gawk
      gnugrep
      iproute2
      iputils
      iw
      kmod
      systemd
    ];
    text = ''
      state=/run/wifi-watchdog/fails
      # "<N>" prefixes set the journal priority; LogLevelMax=notice below
      # drops everything quieter, so only these warnings reach the journal.
      warn() { echo "<4>$*"; }

      # Re-asserted every run: a driver reload (below) brings wlan0 back with
      # the kernel's default, power-saving on.
      iw dev ${iface} set power_save off 2>/dev/null || true

      fails=$(cat "$state" 2>/dev/null || echo 0)
      gw=$(ip -4 route show default dev ${iface} | awk '{print $3; exit}')

      if [ -n "$gw" ] && ping -c 3 -W 2 -I ${iface} "$gw" >/dev/null 2>&1; then
        if [ "$fails" -gt 0 ]; then
          warn "wifi recovered after $fails failed check(s)"
        fi
        echo 0 >"$state"
        exit 0
      fi

      fails=$((fails + 1))
      echo "$fails" >"$state"
      warn "gateway ''${gw:-(no default route)} unreachable on ${iface} ($fails consecutive)"

      case "$fails" in
        3)
          warn "restarting wpa_supplicant"
          systemctl restart wpa_supplicant.service
          ;;
        6)
          warn "reloading brcmfmac"
          systemctl stop wpa_supplicant.service
          modprobe -r brcmfmac_cyw brcmfmac || warn "brcmfmac unload failed"
          sleep 2
          modprobe brcmfmac
          systemctl start wpa_supplicant.service
          ;;
      esac

      if [ "$fails" -ge 15 ]; then
        uptime_s=$(cut -d. -f1 /proc/uptime)
        if [ "$uptime_s" -lt 1800 ]; then
          exit 0
        fi
        # Klipper prints from local storage and doesn't need wifi; a reboot
        # would kill the print. No answer from moonraker = can't confirm idle.
        status=$(curl -sf --max-time 5 \
          "http://127.0.0.1:7125/printer/objects/query?print_stats=state" || true)
        if echo "$status" | grep -qE '"state": ?"(standby|complete|cancelled|error)"'; then
          warn "rebooting: wifi down for $fails minutes"
          systemctl reboot
        else
          warn "not rebooting: printer busy or moonraker unreachable"
        fi
      fi
    '';
  };
in
{
  systemd.services.wifi-watchdog = {
    description = "Recover a wedged wifi link";
    after = [ "wpa_supplicant.service" ];
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${watchdog}/bin/wifi-watchdog";
      RuntimeDirectory = "wifi-watchdog";
      # Keep the counter between runs (RuntimeDirectory is removed when a
      # oneshot finishes otherwise).
      RuntimeDirectoryPreserve = true;
      # Also hides systemd's own "Starting/Finished" lines for every
      # once-a-minute run.
      LogLevelMax = "notice";
    };
  };

  systemd.timers.wifi-watchdog = {
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      OnUnitActiveSec = "1min";
      AccuracySec = "10s";
    };
  };
}
