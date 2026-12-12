{
  pkgs,
  lib,
  ...
}:
let
  configDir = "/var/lib/jellyfin/config";

  # Transcoding settings pinned in encoding.xml on every start, so they survive
  # a wipe of the server. Values are Jellyfin's own element names/strings.
  #
  # Not using services.jellyfin.{hardwareAcceleration,transcoding} +
  # forceEncodingConfig: that replaces the whole file whenever it differs, and
  # Jellyfin fills in its own defaults on every start, so it backs up + rewrites
  # every restart. Its template also writes codec names like "mpeg2" (Jellyfin
  # matches "mpeg2video", so MPEG-2 hw decode silently never enables) and never
  # writes EnableSegmentDeletion. This only touches the keys below and leaves
  # the rest editable from the dashboard.
  encodingSettings = {
    # QSV on the UHD 770 (i5-12500, Gen12), which Jellyfin recommends for
    # Intel Gen12+. Needs vpl-gpu-rt (below) - without it every QSV session
    # fails with "Error creating a MFX session: -9". Was VA-API on the 3060's
    # UHD 630, which vpl-gpu-rt doesn't support.
    HardwareAccelerationType = "qsv";
    QsvDevice = "/dev/dri/renderD128";
    EnableHardwareEncoding = "true";
    # Low-power (VDENC) encoders: faster than the full encoder on Gen12
    # (~2.2x vs ~1.6x on a 4K HEVC test, 2026-12-12). Need HuC firmware for
    # bitrate control - dmesg should say "HuC: authenticated".
    EnableIntelLowPowerHevcHwEncoder = "true";
    EnableIntelLowPowerH264HwEncoder = "true";
    # HEVC output is what makes 4K fit under RemoteClientBitrateLimit. Jellyfin
    # (10.11) only encodes 8-bit Main here, even when the client asks for
    # main10 + HDR10.
    AllowHevcEncoding = "true";
    # HDR -> SDR via OpenCL on the GPU (intel-compute-runtime). Every
    # HDR transcode gets tonemapped whatever the client supports - with this
    # off, 8-bit output would carry the HDR picture untonemapped instead.
    EnableTonemapping = "true";
    EnableDecodingColorDepth10Hevc = "true";
    EnableDecodingColorDepth10Vp9 = "true";
    # Pause transcodes that are far enough ahead, and clean up old segments.
    EnableThrottling = "true";
    EnableSegmentDeletion = "true";
    # Becomes hevc_qsv -preset veryfast. Kept from the UHD 630, where VA-API
    # only took levels 1/4/7 and medium ran ~1x at 4K next to a second stream;
    # QSV takes every preset, so this can be revisited.
    EncoderPreset = "veryfast";
    # Everything the iGPU can decode. AV1 since the move to the i5-12500
    # (UHD 770, Gen12) - decode only, it has no AV1 encoder (vainfo lists just
    # VAEntrypointVLD for AV1Profile0), so output stays HEVC/H.264.
    HardwareDecodingCodecs = [
      "av1"
      "h264"
      "hevc"
      "mpeg2video"
      "vc1"
      "vp8"
      "vp9"
    ];
  };

  # system.xml (Dashboard -> Playback -> Streaming).
  serverSettings = {
    # Bits/s, per stream - enough for 4K HEVC. Anything over it gets a
    # (hardware) transcode down to fit. jellyfin-bitrate-share below lowers it
    # per user when other remote streams are already using the upload.
    RemoteClientBitrateLimit = "20000000";
  };

  # Total upload (~30 Mbps) shared between remote streams, less some headroom.
  remoteUploadBudget = 28000000;
  # Lowest per-user limit handed out - still a watchable 1080p.
  remoteBitrateFloor = 8000000;

  # network.xml (Dashboard -> Networking).
  networkSettings = {
    # Caddy fronts the public domain, so trust its X-Forwarded-For - otherwise
    # every remote client shows up as 127.0.0.1, counts as LAN, and skips
    # RemoteClientBitrateLimit.
    KnownProxies = [ "127.0.0.1" ];
  };

  # Sets just the given keys in one of Jellyfin's config XMLs. String values
  # become element text, lists become <string> children.
  applySettings = pkgs.writeText "jellyfin-apply-settings.py" ''
    import json
    import os
    import sys
    import xml.etree.ElementTree as ET

    path, root_tag, settings = sys.argv[1], sys.argv[2], json.loads(sys.argv[3])
    ET.register_namespace("xsi", "http://www.w3.org/2001/XMLSchema-instance")
    ET.register_namespace("xsd", "http://www.w3.org/2001/XMLSchema")

    if os.path.exists(path):
        tree = ET.parse(path)
    else:
        # Fresh install: Jellyfin fills in every other option with its defaults.
        tree = ET.ElementTree(ET.Element(root_tag))
    root = tree.getroot()

    def child(tag):
        el = root.find(tag)
        if el is None:
            el = ET.SubElement(root, tag)
        return el

    for tag, value in settings.items():
        el = child(tag)
        # Unset options are written as <Tag xsi:nil="true" />.
        el.attrib.pop("{http://www.w3.org/2001/XMLSchema-instance}nil", None)
        if isinstance(value, list):
            for old in list(el):
                el.remove(old)
            el.text = None
            for item in value:
                ET.SubElement(el, "string").text = item
        else:
            el.text = value

    ET.indent(tree, space="  ")
    tree.write(path, encoding="utf-8", xml_declaration=True)
  '';

  applyTo = file: rootTag: settings: ''
    ${lib.getExe pkgs.python3} ${applySettings} ${configDir}/${file} ${rootTag} \
      ${lib.escapeShellArg (builtins.toJSON settings)}
  '';
in
{
  environment.sessionVariables = {
    LIBVA_DRIVER_NAME = "iHD";
  };

  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [
      # iHD VA-API driver: QSV decodes/encodes through it.
      intel-media-driver
      # oneVPL runtime for Gen12+ - what QSV actually loads.
      vpl-gpu-rt
      # OpenCL for tonemapping. Not -legacy1 (Gen8-11, needed on the UHD 630):
      # it still runs on the UHD 770 but tonemapped 4K HDR at 1.09x realtime,
      # this does 3.2x (hevc_qsv, 2026-12-12).
      intel-compute-runtime
    ];
  };

  users.users.jellyfin.extraGroups = [
    "video"
    "render"
  ];

  services.jellyfin = {
    enable = true;
    openFirewall = true;
    user = "jellyfin";
  };

  # Runs as the jellyfin user before the server starts (and so before it reads
  # its config XMLs).
  systemd.services.jellyfin = {
    preStart = ''
      mkdir -p ${configDir}
      ${applyTo "encoding.xml" "EncodingOptions" encodingSettings}
      ${applyTo "system.xml" "ServerConfiguration" serverSettings}
      ${applyTo "network.xml" "NetworkConfiguration" networkSettings}
    '';
    # Upstream's unit sets TimeoutSec=15, and this preStart counts against it.
    # Under disk load (restic's prune, a nixos-rebuild activation) it took
    # >15s and systemd killed it before Jellyfin even ran - 3 failed starts on
    # 2026-12-05, and restic's cleanup (which starts jellyfin again) timed out
    # with it and reported the backup as failed. Overrides only the start half.
    serviceConfig.TimeoutStartSec = "2min";
  };

  # Splits remoteUploadBudget between remote streams (see bitrate-share.py):
  # first remote viewer gets RemoteClientBitrateLimit, the next gets what's
  # left. Needs an API key (Dashboard -> API Keys) in /etc/jellyfin-bitrate.env
  # as JELLYFIN_API_KEY=..., root-only - like /etc/cloudflare.env.
  systemd.services.jellyfin-bitrate-share = {
    description = "Share upload bandwidth between remote Jellyfin streams";
    after = [ "jellyfin.service" ];
    wants = [ "jellyfin.service" ];
    wantedBy = [ "multi-user.target" ];
    environment = {
      JELLYFIN_URL = "http://127.0.0.1:8096";
      TOTAL_BITRATE = toString remoteUploadBudget;
      MAX_BITRATE = serverSettings.RemoteClientBitrateLimit;
      FLOOR_BITRATE = toString remoteBitrateFloor;
      POLL_SECONDS = "5";
    };
    serviceConfig = {
      ExecStart = "${lib.getExe pkgs.python3} -u ${./bitrate-share.py}";
      EnvironmentFile = "/etc/jellyfin-bitrate.env";
      DynamicUser = true;
      Restart = "always";
      RestartSec = 10;
    };
  };
}
