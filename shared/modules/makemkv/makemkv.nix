{
  config,
  lib,
  pkgs,
  utils,
  ...
}:
let
  cfg = config.modules.makemkv;

  # MakeMKV pairs /dev/sgN with /sys/class/scsi_generic/sgN, and the
  # container sees the host's /sys. Passing a drive under another name (e.g.
  # the udev symlink /dev/bluray-sg as /dev/sg0) breaks that pairing once
  # the host numbering shifts: on Dec 2026 the drive was host sg2, so the
  # container's /dev/sg0 looked like the WD disk and MakeMKV reported "can't
  # find any usable optical drives". This renames each passed-through node
  # to the name /sys gives its device number. Runs as root at container
  # start (jlesage's cont-init.d); /bin/sh is the image's busybox.
  # MakeMKV names each title "<disc>_tNN.mkv", but Jellyfin needs "SxxEyy" in
  # the name to match a file to an episode. Renames a season folder's rips in
  # title order (usually, not always, episode order - hence the plan with
  # lengths first). Usage: name-episodes <dir> <show> <season> <first ep> [-y]
  nameEpisodes = pkgs.writeShellApplication {
    name = "name-episodes";
    runtimeInputs = [
      pkgs.mkvtoolnix-cli
      pkgs.jq
      pkgs.coreutils
    ];
    text = ''
      if [ $# -lt 4 ]; then
        echo "usage: name-episodes <dir> <show> <season> <first episode> [-y]" >&2
        echo "  e.g. name-episodes \"/media/storage/shows/Show/Season 02\" Show 2 9" >&2
        exit 1
      fi
      dir=$1 show=$2 season=$3 ep=$4 yes=''${5:-}

      # MakeMKV's own files only, in title order (_t2 before _t10).
      # Disc names have underscores too, so sort on the trailing number.
      mapfile -t files < <(find "$dir" -maxdepth 1 -type f -name '*_t[0-9]*.mkv' -printf '%f\n' |
        sed -E 's/^.*_t([0-9]+)\.mkv$/\1\t&/' | sort -n -k1,1 | cut -f2-)
      if [ ''${#files[@]} -eq 0 ]; then
        echo "no MakeMKV *_tNN.mkv files in $dir" >&2
        exit 1
      fi

      targets=()
      clash=0
      for f in "''${files[@]}"; do
        target=$(printf '%s S%02dE%02d.mkv' "$show" "$((10#$season))" "$((10#$ep))")
        secs=$(mkvmerge -J "$dir/$f" | jq '.container.properties.duration / 1e9 | floor')
        printf '%-45s %3d:%02d  ->  %s' "$f" $((secs / 60)) $((secs % 60)) "$target"
        if [ -e "$dir/$target" ]; then
          printf '   EXISTS'
          clash=1
        fi
        printf '\n'
        targets+=("$target")
        ep=$((10#$ep + 1))
      done
      if [ "$clash" -eq 1 ]; then
        echo "some targets already exist - nothing renamed" >&2
        exit 1
      fi

      if [ "$yes" != "-y" ]; then
        read -r -p "Rename these ''${#files[@]} files? [y/N] " answer
        [ "$answer" = y ] || [ "$answer" = Y ] || { echo "nothing renamed"; exit 0; }
      fi
      for i in "''${!files[@]}"; do
        mv -n -- "$dir/''${files[$i]}" "$dir/''${targets[$i]}"
      done
      echo "renamed ''${#files[@]} files"
    '';
  };

  fixDeviceNames = pkgs.writeScript "makemkv-fix-device-names" ''
    #!/bin/sh
    tmp=$(mktemp -d /dev/fix-names.XXXXXX) || exit 0
    fix() { # fix <node glob> <sysfs class> <c|b>
      for node in $1; do
        [ -e "$node" ] && [ ! -d "$node" ] || continue
        dev="$((0x$(stat -c %t "$node"))):$((0x$(stat -c %T "$node")))"
        for s in /sys/class/$2/*; do
          [ "$(cat "$s/dev" 2>/dev/null)" = "$dev" ] || continue
          name=$(basename "$s")
          [ "$node" = "/dev/$name" ] && break
          mknod "$tmp/$name" "$3" "''${dev%:*}" "''${dev#*:}" || break
          chown "$(stat -c %u:%g "$node")" "$tmp/$name"
          chmod "$(stat -c %a "$node")" "$tmp/$name"
          rm -f "$node"
          echo "renamed $node to /dev/$name to match /sys"
          break
        done
      done
    }
    fix '/dev/sg*' scsi_generic c
    fix '/dev/sr*' block b
    for f in "$tmp"/*; do [ -e "$f" ] && mv "$f" /dev/; done
    rmdir "$tmp"
    exit 0
  '';
in
{
  options.modules.makemkv = {
    enable = lib.mkEnableOption "jlesage/makemkv container (MakeMKV with a web-based GUI)";

    imageTag = lib.mkOption {
      type = lib.types.str;
      default = "latest";
      description = "Tag of the jlesage/makemkv image to run.";
    };

    webPort = lib.mkOption {
      type = lib.types.port;
      default = 5800;
      description = "Host port for the application's web GUI.";
    };

    vncPort = lib.mkOption {
      type = lib.types.port;
      default = 5900;
      description = "Host port for the application's GUI via VNC.";
    };

    openFirewall = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Whether to open webPort/vncPort in the firewall.";
    };

    configDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/makemkv/config";
      description = "Host directory bind-mounted to /config - MakeMKV settings, registration key, logs.";
    };

    outputDir = lib.mkOption {
      type = lib.types.str;
      default = "/var/lib/makemkv/output";
      description = "Host directory bind-mounted to /output - where ripped MKV files are written.";
    };

    showsDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        Optional host directory bind-mounted to /shows, for TV discs. Rips still
        default to /output; pick e.g. "/shows/<Show>/Season 01" as MakeMKV's
        output folder before ripping a series, so it lands in the layout
        Jellyfin's Shows library expects.
      '';
    };

    storageDir = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = "Optional host directory bind-mounted read-only to /storage, e.g. a folder of ISOs to rip from instead of a physical drive.";
    };

    devices = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "/dev/sr0"
        "/dev/sg0"
      ];
      description = ''
        Device nodes to pass through for optical drive access. Must include
        both the drive's block device (/dev/srN) and its matching SCSI
        generic device (/dev/sgN) - MakeMKV won't detect the drive without
        the latter. Numbering is machine-specific, so set this per-host
        (check with `lsscsi` or `ls /dev/sr* /dev/sg*`). A "host:container"
        entry maps a host path (e.g. a stable udev symlink) to a different
        path inside the container.
      '';
    };

    startWithDevice = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "/dev/bluray-sg";
      description = ''
        If set, start the container only while this device node exists,
        instead of at boot, and stop it when it goes away. For a USB drive
        that isn't always attached: docker refuses to start without the
        `devices` nodes, so an autoStart container fails at boot and hits
        systemd's start limit. Use the drive's SCSI generic node (or a udev
        symlink to it), not /dev/srN: systemd's cdrom rules mark an empty
        drive's srN SYSTEMD_READY=0, so its .device unit stays inactive
        until a disc is in (found Dec 2026). The node must be tagged for
        systemd in udev (`TAG+="systemd"`) to get a .device unit.
      '';
    };

    puid = lib.mkOption {
      type = lib.types.int;
      default = 1000;
      description = "User ID the application runs as inside the container (must be able to read/write outputDir).";
    };

    pgid = lib.mkOption {
      type = lib.types.int;
      default = 1000;
      description = "Group ID the application runs as inside the container.";
    };

    timezone = lib.mkOption {
      type = lib.types.str;
      default = config.time.timeZone;
      description = "Timezone passed to the container.";
    };

    extraEnvironment = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = {
        MAKEMKV_KEY = "T-vwvnrmF87JuRPLYYO8HnIrZR_LCAF7JXs9iJEm10moGpjEgkvmPTsf6Ox4BI@N5rPp";
        AUTO_DISC_RIPPER = "1";
      };
      description = "Extra environment variables passed to the container, e.g. MAKEMKV_KEY, VNC_PASSWORD, AUTO_DISC_RIPPER.";
    };
  };

  config = lib.mkIf cfg.enable {
    # /dev/sgN (SCSI generic) nodes don't exist unless this is loaded - it's
    # not autoloaded by NixOS's default kernel/udev setup.
    boot.kernelModules = [ "sg" ];

    environment.systemPackages = [ nameEpisodes ];

    virtualisation = {
      docker.enable = lib.mkDefault true;
      oci-containers.backend = lib.mkDefault "docker";

      oci-containers.containers.makemkv = {
        image = "jlesage/makemkv:${cfg.imageTag}";
        autoStart = cfg.startWithDevice == null;

        ports = [
          "${toString cfg.webPort}:5800"
          "${toString cfg.vncPort}:5900"
        ];

        volumes = [
          "${cfg.configDir}:/config"
          "${cfg.outputDir}:/output"
          # Runs before the image's own 54-check-optical-drive.sh.
          "${fixDeviceNames}:/etc/cont-init.d/53-fix-device-names.sh:ro"
        ]
        ++ lib.optional (cfg.showsDir != null) "${cfg.showsDir}:/shows"
        ++ lib.optional (cfg.storageDir != null) "${cfg.storageDir}:/storage:ro";

        environment = {
          USER_ID = toString cfg.puid;
          GROUP_ID = toString cfg.pgid;
          TZ = cfg.timezone;
        }
        // cfg.extraEnvironment;

        extraOptions = map (
          dev: "--device=${if lib.hasInfix ":" dev then dev else "${dev}:${dev}"}"
        ) cfg.devices;
      };
    };

    # Plugging the drive in activates its .device unit, which pulls the
    # container in (WantedBy); unplugging stops it (BindsTo).
    systemd.services.docker-makemkv = lib.mkIf (cfg.startWithDevice != null) (
      let
        deviceUnit = "${utils.escapeSystemdPath cfg.startWithDevice}.device";
      in
      {
        wantedBy = [ deviceUnit ];
        bindsTo = [ deviceUnit ];
        after = [ deviceUnit ];
      }
    );

    systemd.tmpfiles.rules = [
      "d ${cfg.configDir} 0755 ${toString cfg.puid} ${toString cfg.pgid} -"
      "d ${cfg.outputDir} 0755 ${toString cfg.puid} ${toString cfg.pgid} -"
    ]
    ++ lib.optional (
      cfg.showsDir != null
    ) "d ${cfg.showsDir} 0755 ${toString cfg.puid} ${toString cfg.pgid} -";

    networking.firewall = lib.mkIf cfg.openFirewall {
      allowedTCPPorts = [
        cfg.webPort
        cfg.vncPort
      ];
    };
  };
}
