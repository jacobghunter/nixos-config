{ lib, pkgs, ... }:

# Nightly restic backup of the server's state onto the external media drive,
# so a dead boot drive is a reinstall + `restic restore`, not a data rescue
# (the Micron SSD died 2026-11-27 and took attic, qBittorrent, secrets, SSH
# host keys and Tailscale state with it).
#
# Restore: the module installs a `restic-nightly` wrapper with the repo and
# password preset - `sudo restic-nightly snapshots`, then e.g.
#   sudo restic-nightly restore latest --target /tmp/r --include /var/lib/jellyfin
# On a fresh install (no wrapper yet): restic -r /media/storage/backups/nixos-server \
#   -p /media/storage/backups/restic-password restore latest --target /
let
  backupDir = "/media/storage/backups";

  # Services whose SQLite databases are in the backup: stopped for the
  # snapshot so their files are consistent. A few minutes of downtime at 04:30.
  quiesce = [
    "jellyfin"
    "calibre-web"
    "atticd"
  ];

  # Same ntfy topic as smartd/scrutiny (see media-disk.nix).
  notifyFailure = pkgs.writeShellScript "backup-failed-ntfy" ''
    . /etc/ntfy.env
    ${lib.getExe pkgs.curl} -fsS --retry 3 -o /dev/null \
      -H "Title: nixos-server backup failed" -H "Priority: high" -H "Tags: warning,floppy_disk" \
      -d "restic-backups-nightly failed - journalctl -u restic-backups-nightly" "$NTFY_URL"
  '';
in
{
  services.restic.backups.nightly = {
    repository = "${backupDir}/nixos-server";
    # Kept next to the repo, on the external drive: the whole point is
    # surviving a dead boot drive, and encryption buys nothing for a disk in
    # the same box. Keep a copy in the password manager too.
    passwordFile = "${backupDir}/restic-password";
    initialize = true;

    paths = [
      "/var/lib" # service state: jellyfin, calibre-web, attic, pihole, tailscale, uid/gid maps
      "/etc" # *.env secrets, SSH host keys, machine-id, shadow, pihole
      "/root" # attic login, rescue leftovers
      "/home"
    ];
    exclude = [
      "/var/lib/docker" # images re-pull; makemkv's config comes from Nix
      "/var/lib/private/ollama" # models re-download
      "/var/lib/systemd/coredump"
      "/var/lib/jellyfin/transcodes"
      "/var/lib/jellyfin/log"
    ];

    backupPrepareCommand = "${pkgs.systemd}/bin/systemctl stop ${lib.concatStringsSep " " quiesce}";
    # Runs as ExecStopPost, so services come back even if the backup fails.
    # --no-block: waiting on the starts put a slow jellyfin/calibre-web start
    # (their preStarts, under prune I/O) inside this unit's 90s stop timeout -
    # on 2026-12-05 that marked a good snapshot as a failed backup and sent the
    # ntfy alert. Each service's own failure/restart handling covers the start.
    backupCleanupCommand = "${pkgs.systemd}/bin/systemctl start --no-block ${lib.concatStringsSep " " quiesce}";

    timerConfig = {
      OnCalendar = "04:30";
      Persistent = true;
      RandomizedDelaySec = "15m";
    };
    pruneOpts = [
      "--keep-daily 7"
      "--keep-weekly 4"
      "--keep-monthly 6"
    ];
  };

  systemd.services = {
    restic-backups-nightly = {
      # Never back up into the empty mountpoint on the boot drive.
      unitConfig.RequiresMountsFor = backupDir;
      onFailure = [ "backup-failed-ntfy.service" ];
    };
    backup-failed-ntfy = {
      description = "Alert via ntfy that the nightly backup failed";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = notifyFailure;
      };
    };
  };
}
