{ config, lib, ... }:
{
  services.homepage-dashboard = {
    enable = true;
    # Fronted by caddy on :80 (nixos-server/modules/caddy) - no need for
    # this to be reachable directly from outside the host.
    openFirewall = false;
    listenPort = 8083;
    # caddy proxies the Host header through unchanged, so requests via
    # http://server.home arrive with no port suffix; the :8083
    # entries are for hitting this service directly for debugging.
    # The tailnet name is a fallback for when server.home doesn't resolve
    # (the tiles still link to server.home, so they need DNS working).
    allowedHosts = "nixos-server.local,nixos-server.tail69efc.ts.net,server.home,go,localhost,127.0.0.1,192.168.1.167,localhost:8083,127.0.0.1:8083";

    # Secrets (API keys/passwords) are NOT stored in the nix store.
    # Create this file on the server by hand after deploying, see nixos-server/homepage.nix comment below.
    environmentFiles = [ "/etc/homepage-dashboard-secrets.env" ];

    widgets = [
      {
        resources = {
          cpu = true;
          memory = true;
          disk = [
            "/"
            "/media/storage"
          ];
        };
      }
      {
        search = {
          provider = "duckduckgo";
          target = "_blank";
        };
      }
    ];

    services = [
      {
        Media = [
          {
            Jellyfin = {
              icon = "jellyfin.png";
              href = "http://server.home:8096";
              description = "Media server";
              widget = {
                type = "jellyfin";
                url = "http://server.home:8096";
                key = "{{HOMEPAGE_VAR_JELLYFIN_KEY}}";
                # Jellyfin 12 dropped the /emby/ route prefix that the default
                # (v1) widget calls, so it 404s; v2 uses the plain routes.
                version = 2;
              };
            };
          }
          {
            MakeMKV = {
              icon = "mdi-disc";
              href = "http://server.home:5800";
              description = "Disc ripper";
            };
          }
          {
            "Calibre-Web" = {
              icon = "calibre-web.png";
              href = "http://server.home:8085";
              description = "Ebook library / Kobo sync";
            };
          }
        ];
      }
      {
        Printing = [
          {
            Mainsail = {
              icon = "mainsail.png";
              href = "http://printer.home";
              description = "Sovol SV06 (Klipper)";
              widget = {
                # Talks to Moonraker directly; the server is a trusted client
                # (192.168.0.0/16), so no API key is needed.
                type = "moonraker";
                url = "http://printer.home:7125";
              };
            };
          }
        ];
      }
      {
        Network = [
          {
            "Pi-hole" = {
              icon = "pi-hole.png";
              # Pi-hole moved to the rpi (nixos-pihole) - resolved via its own
              # Pi-hole local DNS record now that mDNS/avahi isn't in the loop.
              href = "http://pihole.home";
              description = "DNS ad-blocker";
              widget = {
                type = "pihole";
                url = "http://pihole.home";
                version = 6;
                key = "{{HOMEPAGE_VAR_PIHOLE_KEY}}";
              };
            };
          }
          {
            "Pi-hole (backup)" = {
              icon = "pi-hole.png";
              # Backup Pi-hole on this server (shared/modules/pihole). Its web
              # UI is on 8053 because caddy owns 80.
              href = "http://server.home:8053/admin";
              description = "Backup DNS ad-blocker";
              widget = {
                type = "pihole";
                # Loopback, not server.home: the widget shouldn't depend on
                # DNS to report on the DNS server.
                url = "http://127.0.0.1:8053";
                version = 6;
                # Both Pi-holes share the same admin password (module default).
                key = "{{HOMEPAGE_VAR_PIHOLE_KEY}}";
              };
            };
          }
        ];
      }
      {
        Storage = [
          {
            Scrutiny = {
              icon = "scrutiny.png";
              href = "http://server.home:8084";
              description = "Drive health (SMART)";
              widget = {
                type = "scrutiny";
                url = "http://127.0.0.1:8084";
              };
            };
          }
        ];
      }
      {
        Nix = [
          {
            Attic = {
              icon = "mdi-package-variant-closed";
              href = "http://server.home:8081";
              description = "Nix binary cache";
            };
          }
        ];
      }
      {
        AI = [
          {
            Ollama = {
              icon = "ollama.png";
              href = "http://server.home:11434";
              description = "Local LLM server";
            };
          }
        ];
      }
    ];
  };

  # nixpkgs' module writes the YAML into /etc but never restarts homepage, and
  # homepage only reads it at startup - so config changes (e.g. the Jellyfin
  # widget's version bump, 2026-12) silently didn't apply until a manual restart.
  systemd.services.homepage-dashboard.restartTriggers = lib.mapAttrsToList (_: f: f.source) (
    lib.filterAttrs (n: _: lib.hasPrefix "homepage-dashboard/" n) config.environment.etc
  );
}
