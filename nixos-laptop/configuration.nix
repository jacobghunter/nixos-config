# ~/nixos-config/configuration.nix
{ pkgs, ... }:

{
  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;
    initrd.kernelModules = [ "i915" ];

    # QEMU emulation for cross-building aarch64
    binfmt.emulatedSystems = [ "aarch64-linux" ];
  };

  # Hardware Acceleration (Video)
  hardware.graphics = {
    enable = true;
    extraPackages = with pkgs; [ intel-media-driver ];
  };

  networking = {
    hostName = "nixos-laptop";
    networkmanager = {
      enable = true;
      # Wake from sleep on a magic packet (`wake-laptop` on nixos-server), on
      # whichever link is up: Wi-Fi (iwlwifi WoWLAN) or the dock's ethernet
      # (e1000e). Defaults for every connection, applied when one activates.
      # NM wants the raw flag values here: wifi magic = 0x8, ethernet magic = 0x40.
      settings.connection = {
        "wifi.wake-on-wlan" = 8;
        "ethernet.wake-on-lan" = 64;
      };
    };
    enableIPv6 = false;
    firewall.allowedTCPPorts = [
      7236
      7250
    ];
    firewall.allowedUDPPorts = [
      7236
    ];
  };

  # MakeMKV for ripping on the road with the server's USB Blu-ray drive
  # (HL-DT-ST BP60NB10) while away from nixos-server. Web GUI at
  # http://localhost:5800 (not opened in the firewall). Same setup as the
  # server: pass the drive via stable udev symlinks (sgN numbering shifts on
  # replug) and let the module rename them to the real sgN/srN at container
  # start. Both nodes are group cdrom (gid 24).
  modules.makemkv = {
    enable = true;
    devices = [
      "/dev/bluray:/dev/sr0"
      "/dev/bluray-sg:/dev/sg0"
    ];
    extraEnvironment.SUP_GROUP_IDS = "24";
    # The drive is only plugged in sometimes: start on plug, stop on unplug.
    startWithDevice = "/dev/bluray-sg";
    # Copy these to the server's /media/storage/{movies,shows} once home.
    outputDir = "/home/jacob/Videos/makemkv";
    pgid = 100; # users
  };

  # Steam
  programs.steam = {
    enable = true;
    remotePlay.openFirewall = true; # Open ports in the firewall for Steam Remote Play
    dedicatedServer.openFirewall = true; # Open ports in the firewall for Source Dedicated Server
    localNetworkGameTransfers.openFirewall = true; # Open ports in the firewall for Steam Local Network Game Transfers
  };

  services = {
    # Same symlinks as nixos-server, plus TAG+="systemd" on the sg node so
    # systemd tracks it as dev-bluray\x2dsg.device for makemkv.startWithDevice.
    udev.extraRules = ''
      SUBSYSTEM=="block", KERNEL=="sr*", ATTRS{vendor}=="HL-DT-ST", ATTRS{model}=="BD-RE BP60NB10*", SYMLINK+="bluray"
      SUBSYSTEM=="scsi_generic", ATTRS{vendor}=="HL-DT-ST", ATTRS{model}=="BD-RE BP60NB10*", SYMLINK+="bluray-sg", TAG+="systemd"
    '';

    # --- POWER MANAGEMENT ---
    power-profiles-daemon.enable = true;
    tlp = {
      enable = false;
      settings = {
        CPU_SCALING_GOVERNOR_ON_AC = "performance";
        CPU_SCALING_GOVERNOR_ON_BAT = "powersave";

        CPU_ENERGY_PERF_POLICY_ON_AC = "performance";
        CPU_ENERGY_PERF_POLICY_ON_BAT = "power";

        # Fix slow internet
        WIFI_PWR_ON_AC = "off";
        WIFI_PWR_ON_BAT = "off";

        # Keep bluetooth on
        BLUETOOTH_PWR_ON_AC = "on";
        BLUETOOTH_PWR_ON_BAT = "on";
        USB_EXCLUDE_BTUSB = 1;
        USB_DENYLIST = "8087:0033";

        # Optional: Charge thresholds for ThinkPad longevity (starts charging at 75%, stops at 80%)
        # START_CHARGE_THRESH_BAT0 = 75;
        # STOP_CHARGE_THRESH_BAT0 = 80;
      };
    };
  };

  imports = [
    ./modules/kanata
  ];
}
