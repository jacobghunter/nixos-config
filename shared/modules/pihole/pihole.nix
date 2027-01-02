{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.modules.pihole;
in
{
  options.modules.pihole = {
    enable = lib.mkEnableOption "Pi-hole DNS + ad-blocking";

    interface = lib.mkOption {
      type = lib.types.str;
      description = "Network interface pi-hole should bind DNS to.";
      example = "eth0";
    };

    domain = lib.mkOption {
      type = lib.types.str;
      default = "homelab.me";
      description = "Local domain pi-hole answers for.";
    };

    upstreams = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "1.1.1.1"
        "1.1.1.2"
      ];
      description = "Upstream DNS resolvers.";
    };

    routerIP = lib.mkOption {
      type = lib.types.str;
      default = "192.168.1.1";
      description = "Router/gateway IP - used for the dhcp.router setting and the gateway hosts entry.";
    };

    webPasswordHash = lib.mkOption {
      type = lib.types.str;
      # Shared by every Pi-hole so one password works on all of their web UIs.
      default = "$BALLOON-SHA256$v=1$s=1024,t=32$kVqB62qUpnPUQulGDapmBA==$pFYWzIfOzQKS+vs6LcQPz9wfqhkJANVE8pD+PvwumFI=";
      description = "Balloon-hashed admin web password for the pi-hole webserver API.";
    };

    webPort = lib.mkOption {
      type = lib.types.port;
      default = 80;
      description = "Port for the pi-hole web interface. Change it on hosts where something else (e.g. caddy) already has 80.";
    };

    localDnsRecords = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = import ./local-records.nix;
      example = {
        "server.home" = "192.168.1.167";
      };
      description = "Local DNS records pi-hole should answer for, as hostname -> IP. Defaults to the shared set in local-records.nix.";
    };
  };

  config = lib.mkIf cfg.enable {
    services = {
      # DISABLE separate dnsmasq (Pi-hole provides its own)
      dnsmasq.enable = false;

      # PI-HOLE FTL ENGINE
      pihole-ftl = {
        enable = true;
        # nixpkgs' v6.6.2 segfaulted on aarch64 right after "Database
        # successfully initialized" (thread-safety regression); we overrode to
        # v6.7 until nixpkgs moved past it. Dropped 2026-12 when nixpkgs shipped
        # 6.9 - if the Pi crash loops again, check FTL's changelog first.
        lists = [
          {
            url = "https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts";
            type = "block";
            enabled = true;
            description = "Steven Black's HOSTS";
          }
        ];
        openFirewallDNS = true;
        openFirewallDHCP = true;
        openFirewallWebserver = true;

        settings = {
          # DHCP SERVER (Default is OFF - set active=true if you want Pi-hole to be your router's DHCP)
          dhcp = {
            active = false;
            router = cfg.routerIP;
          };

          dns = {
            inherit (cfg) domain;
            inherit (cfg) interface;
            inherit (cfg) upstreams;
            # The default (LOCAL) only answers the host's own subnets, and a
            # tailnet client never is one (tailscale0 is a /32) - so DNS over
            # Tailscale timed out on both Pi-holes (2027-01). ALL leaves
            # filtering to the firewall/router: never forward port 53 here.
            #
            # Manual step so *.home resolves away from home: Tailscale admin
            # console > DNS > Add nameserver > Custom, once each for
            # nixos-pihole (100.70.48.118) and nixos-server (100.106.109.16),
            # both restricted to the domain "home" (split DNS).
            listeningMode = "ALL";
            hosts = lib.mapAttrsToList (host: ip: "${ip} ${host}") cfg.localDnsRecords;
          };

          webserver = {
            api.pwhash = cfg.webPasswordHash;
            session.timeout = 43200; # 12 hours
          };
        };
        useDnsmasqConfig = true;
      };

      # PI-HOLE WEB INTERFACE
      pihole-web = {
        enable = true;
        ports = [ cfg.webPort ];
      };

      # DISABLE SYSTEMD-RESOLVED STUB (Conflicts with Pi-hole on port 53)
      resolved = {
        enable = true;
        settings."Resolve" = {
          "DNSStubListener" = "no";
          "MulticastDNS" = "no";
        };
      };
    };

    networking.hosts."${cfg.routerIP}" = [
      "gateway.${cfg.domain}"
      "gateway"
    ];

    systemd = {
      # (A tmpfiles rule creating /etc/pihole/versions used to live here, to
      # silence an FTL warning. nixpkgs' module now writes that file itself
      # via environment.etc, so the rule was dropped 2026-12.)

      services = {
        # FTL hardcodes its PID file to /run/pihole-FTL.pid with no config/CLI
        # override (checked --help and --config), but upstream's unit doesn't
        # give it anywhere writable under /run - ReadWritePaths alone doesn't
        # help since that only controls mount read-only-ness, not real Unix
        # ownership (/run itself stays root:root 755). RuntimeDirectory creates
        # a pihole-owned dir on the host; BindPaths remounts it *as* /run inside
        # just this service's sandbox, so the hardcoded path resolves somewhere
        # it can actually write, without touching the real host /run at all.
        pihole-ftl.serviceConfig = {
          RuntimeDirectory = "pihole-ftl";
          BindPaths = [ "/run/pihole-ftl:/run" ];
        };

        # binutils (addr2line) on PATH so any future crash gets a real symbol
        # backtrace instead of "command not found" - upstream's `path` option
        # can't do this: it sets environment.PATH at normal priority, and the
        # module forces environment.PATH itself via lib.mkForce, so `path`'s
        # contribution silently loses (no eval error, just zero effect -
        # confirmed by an identical output hash with/without it). ExecStart
        # isn't forced upstream though, so override that instead.
        pihole-ftl.serviceConfig.ExecStart = lib.mkForce "${pkgs.writeShellScript "pihole-ftl-start" ''
          export PATH="${pkgs.binutils}/bin:$PATH"
          exec ${lib.getExe config.services.pihole-ftl.package} no-daemon
        ''}";

        # pihole-ftl-setup used to exit 1 on every boot after the first because
        # it counted "The item is already present" as a failure; we patched its
        # script. nixpkgs now skips that error itself (checked 2026-12), so the
        # patch is gone.
      };
    };

  };
}
