{ pkgs, ... }:

{
  boot = {
    loader.systemd-boot.enable = true;
    loader.efi.canTouchEfiVariables = true;

    # The boot NVMe may sit in a USB enclosure; without these the initrd can't
    # see it (nvme/xhci are already in the defaults for the internal M.2 slot).
    # vmd: Dell ships the 5000 with SATA/NVMe Operation = "RAID On", which
    # hides the NVMe behind Intel VMD. Set to AHCI/NVMe in the BIOS; this is
    # so a BIOS reset doesn't leave the initrd unable to find root.
    initrd.availableKernelModules = [
      "usb_storage"
      "uas"
      "vmd"
    ];

    # QEMU emulation for cross-building aarch64
    binfmt.emulatedSystems = [ "aarch64-linux" ];

    # BBR instead of cubic: remote Jellyfin streams over lossy wifi (e.g. 0.3%
    # loss at 50ms) cap out around 5-10 Mbps on cubic, BBR holds ~28 Mbps.
    kernelModules = [ "tcp_bbr" ];
    kernel.sysctl = {
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr";

      # Headless and often unattended for weeks: a crashed kernel should
      # reboot, not sit on a frozen screen nobody sees. Panic -> reboot after
      # 10s; an oops (e.g. a GPU driver bug) or a hard-locked CPU (caught by
      # the NMI watchdog) panics instead of limping on half-dead. Soft lockup
      # and hung-task panics stay off: the USB media drive can stall I/O for
      # minutes without anything being wrong.
      "kernel.panic" = 10;
      "kernel.panic_on_oops" = 1;
      "kernel.hardlockup_panic" = 1;
    };

    # The OptiPlex exposes two hardware watchdogs: iTCO_wdt (the PCH TCO
    # timer, the long-standing one) and intel_oc_wdt (newer driver, probes
    # first and takes /dev/watchdog0). Keep only iTCO so systemd's default
    # /dev/watchdog0 is the one we've tested.
    blacklistedKernelModules = [ "intel_oc_wdt" ];
  };

  # Hardware watchdog: PID 1 pets it every ~15s; if the kernel or systemd
  # wedges, the board resets itself after 30s. The 2026-12-13 freeze sat dead
  # for ~3h until a manual power cycle - this is what would have caught it.
  # RebootWatchdogSec (systemd default 10min) covers a reboot that hangs.
  # Needs BIOS "Watchdog Timer Support" = Enabled: with it Disabled (the Dell
  # default) iTCO arms fine but never resets the board - crash test on
  # 2026-12-13 hung until a manual power cycle. Enabled, the same test on
  # 2026-12-14 rebooted by itself ~80s after the crash (2x30s + POST).
  # To re-test: `sudo sysctl kernel.panic=0`, then
  # `echo c | sudo tee /proc/sysrq-trigger`.
  systemd.settings.Manager.RuntimeWatchdogSec = "30s";

  # systemd-oomd ran but watched no cgroups (all of these default to false),
  # so the zram below gave it nothing to act on. With these, each slice gets
  # ManagedOOMMemoryPressure=kill at 80%: under sustained thrashing oomd kills
  # the worst cgroup - a runaway VM or encode job, or worst case a service
  # that then restarts on its own - instead of the whole box freezing.
  systemd.oomd = {
    enableRootSlice = true;
    enableSystemSlice = true;
    enableUserSlices = true;
  };
  # linux-firmware: GuC/HuC/DMC blobs for the UHD 770 (media engines, runtime
  # PM). An Arc A310 (DG2) also won't initialize without its GuC/HuC; it isn't
  # fitted since the move to the OptiPlex 5000 (2026-12-12).
  hardware.enableRedistributableFirmware = true;
  # This host has no hardware-configuration.nix (disko does the disks), so
  # nothing else turns early microcode loading on and the CPU only gets what
  # the BIOS ships. Same rev today (0x3e on BIOS 1.42.0, 2026-12-12); this picks
  # up Intel's later fixes without waiting for a Dell BIOS release.
  hardware.cpu.intel.updateMicrocode = true;

  # Compressed swap in RAM. With 15GiB and no swap at all, a Windows install
  # VM (-m 8G) on top of Jellyfin/Docker froze the box on 2026-12-13 15:53:
  # kernel still answered TCP, but sshd/caddy never replied and the journal
  # stopped until a hard power cycle ~3h later. zram lets the kernel push
  # cold pages out (zstd, ~3:1) instead of thrashing executable pages, and
  # gives systemd-oomd swap usage to act on. No disk swap on the NVMe.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
  };

  networking = {
    hostName = "nixos-server";
    networkmanager.enable = true;

    # Static 192.168.1.167: server.home, go, the attic substituter, Pi deploys and
    # every host's backup DNS point there. On the move to the OptiPlex 5000
    # (2026-12-12) the router kept handing the new MAC a never-expiring .53 lease
    # despite a .167 reservation, so the address no longer depends on DHCP. The
    # router reservation for 08:92:04:dc:66:bf stays, so .167 can't be leased to
    # anything else. DNS matches what DHCP gave: primary Pi-hole, then our own.
    networkmanager.ensureProfiles.profiles.lan = {
      connection = {
        id = "lan";
        type = "ethernet";
        interface-name = "enp0s31f6";
        # Wins over NM's auto-created "Wired connection 1" (priority 0).
        autoconnect-priority = 10;
      };
      ipv4 = {
        method = "manual";
        address1 = "192.168.1.167/24,192.168.1.1";
        dns = "192.168.1.14;192.168.1.167;";
      };
      ipv6.method = "auto";
    };
  };

  services = {
    # SSH for remote access
    openssh.settings = {
      PasswordAuthentication = true;
      KbdInteractiveAuthentication = false;
      PermitRootLogin = "no";
    };

    # For local llms
    ollama.enable = true;

    # Firmware updates (Dell OptiPlex 5000 SFF, BIOS 1.42.0 as of 2026-12-12).
    # Only refreshes the list of available updates - never installs on its
    # own. `fwupdmgr get-updates` to check, `sudo fwupdmgr update` to install;
    # afterwards re-check in the BIOS: SATA/NVMe Operation = AHCI/NVMe (vmd in
    # the initrd covers RAID On, but AHCI is intended), Secure Boot off
    # (systemd-boot is unsigned), AC Recovery = Power On, Deep Sleep off /
    # Wake on LAN = LAN Only, SupportAssist OS Recovery off, Warnings and
    # Errors = Continue on Warnings and Errors (headless - a POST prompt would
    # hang it), Watchdog Timer Support = Enabled (see the watchdog below), BIOSConnect off (fwupd covers updates; it had a pre-boot RCE,
    # CVE-2021-21571), and that it still boots "Linux Boot Manager". A BIOS
    # update can reset any of those. Last two set via sysman on 2026-12-12.
    # BIOS settings are also scriptable from here via dell-wmi-sysman
    # (/sys/class/firmware-attributes/dell-wmi-sysman/attributes).
    fwupd.enable = true;
  };
  # fwupd-refresh runs as its own user with no login session, and
  # refresh-remote only defaults to "yes" for an active local session - so
  # without this every refresh failed with "Failed to obtain auth". Grants
  # metadata refresh only, nothing that installs firmware.
  security.polkit.extraConfig = ''
    polkit.addRule(function(action, subject) {
      if (subject.user == "fwupd-refresh" &&
          (action.id == "org.freedesktop.fwupd.refresh-remote" ||
           action.id == "org.freedesktop.fwupd.get-remotes")) {
        return polkit.Result.YES;
      }
    });
  '';
  # Allow sudo without password
  security.sudo.wheelNeedsPassword = false;

  environment.systemPackages = with pkgs; [
    nodejs
    # Closure diffs between system generations (`nvd diff /run/current-system result`)
    nvd
    # Wake the PC from suspend with a magic packet. Run here rather than from a
    # roaming device: WoL is a LAN broadcast, which doesn't cross Tailscale's
    # subnet route - so from away, `ssh` in and run it (laptop: `wake-pc` alias).
    (writeShellScriptBin "wake-pc" ''
      ${wakeonlan}/bin/wakeonlan -i 192.168.1.255 cc:28:aa:46:2e:ad
    '')
    # The laptop's Wi-Fi and ethernet - only reaches it while it's on the home
    # LAN (a sleeping laptop elsewhere isn't on this network or the tailnet).
    (writeShellScriptBin "wake-laptop" ''
      ${wakeonlan}/bin/wakeonlan -i 192.168.1.255 a0:29:42:c8:3c:e1 9c:2d:cd:fc:ba:8a
    '')
  ];

  modules = {
    # Always-on Claude Code, driven from the phone (Claude app > Code, or
    # claude.ai/code). The service clones the repo, installs its pre-commit
    # hook and trusts it by itself. Manual, once: `claude auth login` (not
    # setup-token - it can't do Remote Control) and `gh auth login` (HTTPS,
    # for the PR workflow in CLAUDE.md), then `sudo systemctl start
    # claude-rc-nixos-config` and `claude-rc-attach nixos-config` to accept
    # the "Enable Remote Control?" consent.
    claude-remote = {
      enable = true;
      projects.nixos-config = {
        path = "/home/jacob/nixos-config";
        repo = "https://github.com/jacobghunter/nixos-config";
      };
      # A classifier approves routine commands instead of a phone prompt for
      # each one. The deny list below still always wins.
      permissionMode = "auto";
      settings.permissions = {
        # Routine read/build/PR commands run without asking. In auto mode the
        # classifier decides everything else - see `ask` for what always prompts.
        allow = [
          "Bash(nix build *)"
          "Bash(nix eval *)"
          "Bash(nix flake check *)"
          "Bash(nix flake show *)"
          "Bash(nix flake metadata *)"
          "Bash(nix log *)"
          "Bash(nix search *)"
          "Bash(nixos-rebuild build *)"
          "Bash(nixos-rebuild dry-build *)"
          "Bash(nvd diff *)"
          "Bash(git status *)"
          "Bash(git diff *)"
          "Bash(git log *)"
          "Bash(git show *)"
          "Bash(git fetch *)"
          "Bash(git switch *)"
          "Bash(git add *)"
          "Bash(git commit *)"
          "Bash(git push -u origin *)"
          "Bash(gh pr create *)"
          "Bash(gh pr view *)"
          "Bash(gh pr list *)"
          "Bash(gh pr diff *)"
          "Bash(gh pr checks *)"
          "Bash(systemctl status *)"
          "Bash(systemctl list-units *)"
          "Bash(journalctl *)"
          "Bash(df *)"
          "Bash(free *)"
          # The nixos MCP is served by home-manager's claude-code plugin.
          "mcp__plugin_claude-code-home-manager_nixos"
        ];

        # Always prompts on the phone, even in auto mode: the classifier
        # approved sudo on its own (a deploy and a systemd-run, Dec 2026).
        # `rebuild` calls sudo from inside the shell function, out of sight
        # of the sudo rule.
        ask = [
          "Bash(sudo *)"
          "Bash(*sudo *)"
          "Bash(rebuild*)"
          "Bash(*nixos-rebuild switch*)"
          "Bash(*nixos-rebuild test*)"
          "Bash(*nixos-rebuild boot*)"
        ];

        # Hard blocks - can't be approved from the phone by a stray tap.
        # Changes reach main only through PRs Jacob merges on GitHub.
        deny = [
          # History / main branch
          "Bash(git push *--force*)"
          "Bash(git push * -f*)"
          "Bash(git push * main)"
          "Bash(git push * main *)"
          "Bash(git push *:main*)"
          "Bash(git reset --hard*)"
          "Bash(gh pr merge *)"
          "Bash(gh repo *)"
          "Bash(gh api *)"
          # Disks (the media drive holds the backups)
          "Bash(*mkfs*)"
          "Bash(*wipefs*)"
          "Bash(*disko --mode*)"
          "Bash(*disko-install*)"
          "Bash(*parted*)"
          "Bash(*dd if=*)"
          "Bash(*rm -rf /*)"
          "Bash(*restic-nightly forget*)"
          "Bash(*restic-nightly prune*)"
          # Remote access - losing these from a phone means a trip home
          "Bash(*tailscale down*)"
          "Bash(*tailscale logout*)"
          # Services stay up - restart (prompts) is the only way to touch one
          "Bash(*systemctl stop *)"
          "Bash(*systemctl disable *)"
          "Bash(*systemctl mask *)"
          "Bash(*systemctl kill *)"
          "Bash(*systemctl isolate *)"
          # Secrets (see CLAUDE.md)
          "Read(//etc/*.env)"
          "Read(//media/storage/backups/restic-password)"
          "Read(//root/**)"
          "Read(~/.ssh/id_*)"
          "Read(~/.config/gh/**)"
          "Bash(*/etc/*.env*)"
          "Bash(*restic-password*)"
        ];
      };
    };

    caddy = {
      enable = true;
      # Flip on once DNS + CF_API_TOKEN env file are ready to expose Jellyfin
      # publicly; leave off for LAN-only (homepage catch-all + go-links).
      cloudflareEnvironmentFile = "/etc/cloudflare.env";
      publicJellyfin.enable = true;
      # Kobo Sync only (/kobo/*) - the Calibre-Web UI stays LAN/Tailscale-only.
      publicCalibreKobo.enable = true;
    };

    # Backup Pi-hole, so DNS survives nixos-pihole going down. Same records,
    # password and blocklists as the Pi (shared module defaults). Web UI moves
    # off 80, which caddy owns: http://server.home:8053/admin
    pihole = {
      enable = true;
      # Onboard Intel I219 on the OptiPlex 5000 (was enp1s0 on the 3060).
      interface = "enp0s31f6";
      webPort = 8053;
    };

    # Remote access to the home network. After the first deploy, run
    # `sudo tailscale up` once, then approve the subnet route + exit node in
    # the Tailscale admin console (and disable key expiry for this machine).
    tailscale = {
      enable = true;
      advertiseRoutes = [ "192.168.1.0/24" ];
      exitNode = true;
    };

    makemkv = {
      enable = true;
      # /dev/sgN numbering shifts whenever USB devices are replugged/moved, so
      # pass the Blu-ray drive via the stable udev symlinks below. Both are
      # group cdrom (gid 24). The container-side names are placeholders: the
      # module renames them to the host's real sgN/srN at container start,
      # which MakeMKV needs (see fixDeviceNames there).
      devices = [
        "/dev/bluray:/dev/sr0"
        "/dev/bluray-sg:/dev/sg0"
      ];
      extraEnvironment.SUP_GROUP_IDS = "24";
      outputDir = "/media/storage/movies";
      # Its own Jellyfin "Shows" library (added in Jellyfin's dashboard).
      showsDir = "/media/storage/shows";
      # Match jellyfin's GID
      pgid = 990;
    };
  };

  # Stable names for the USB Blu-ray drive (see makemkv above).
  services.udev.extraRules = ''
    SUBSYSTEM=="block", KERNEL=="sr*", ATTRS{vendor}=="HL-DT-ST", ATTRS{model}=="BD-RE BP60NB10*", SYMLINK+="bluray"
    SUBSYSTEM=="scsi_generic", ATTRS{vendor}=="HL-DT-ST", ATTRS{model}=="BD-RE BP60NB10*", SYMLINK+="bluray-sg"
  '';

  system.stateVersion = "25.05";
}
