{ lib, pkgs, ... }:

# Temps, CPU fan speed and CPU power every 5s to /var/log/hwmon/<date>.csv.
# Added 2026-12-19 after two hard freezes within minutes of running ffmpeg on
# all 12 threads (12:45 and 13:02), while ~4 days of encoding capped at 6
# threads ran fine. A freeze leaves nothing in the journal, so this fsyncs
# every line: the last rows before a freeze show whether it was running hot,
# the fan had stopped, or power spiked. Read with e.g.
#   tail -n 30 /var/log/hwmon/$(date +%F).csv | column -ts,
{
  systemd.services.hwmon-log = {
    description = "Log temperatures, fan speed and CPU power";
    wantedBy = [ "multi-user.target" ];
    environment.INTERVAL_SECONDS = "5";
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.python3} -u ${./hwmon-log.py}";
      Restart = "always";
      RestartSec = 10;
      # Root only for RAPL's energy_uj (root-only since the Platypus attack).
      LogsDirectory = "hwmon";
      ProtectSystem = "strict";
      ProtectHome = true;
      PrivateNetwork = true;
      PrivateTmp = true;
      NoNewPrivileges = true;
      Nice = 10;
    };
  };

  # ~1.4 MB/day; keep a month.
  systemd.tmpfiles.rules = [ "e /var/log/hwmon - - - 30d" ];
}
