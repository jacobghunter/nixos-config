_:

# Off-site uptime monitor for nixos-server (Gatus). The server's own ntfy
# alerts (smartd, scrutiny, backups) can't fire when it's frozen or the house
# has lost power/internet, so this Pi - at a different house, over Tailscale -
# checks it every 5 minutes and pushes to the same ntfy topic.
#
# Two checks, so an alert says which kind of down it is: Jellyfin failing
# with SSH still answering = ssh in and look at jellyfin; both failing = the
# box or the house is offline (the watchdog should reset a frozen box within
# ~2 min; if it stays down, `ssh nixos-pihole wake-server`, or power-cycle).
#
# Status page: http://nixos-parents:8080 (tailnet only - tailscale0 is a
# trusted interface, the port isn't opened on the parents' LAN). History is
# in memory, so it resets when gatus restarts.
#
# Manual step, once: /etc/ntfy.env on this Pi with NTFY_TOPIC (gatus wants the
# topic on its own, not the full URL the server's file has). From nixos-server:
#   sudo sh -c '. /etc/ntfy.env; echo "NTFY_TOPIC=${NTFY_URL##*/}"' \
#     | ssh nixos-parents 'sudo install -m600 /dev/stdin /etc/ntfy.env && sudo systemctl restart gatus'
let
  # nixos-server's Tailscale address (stable per node; MagicDNS would add a
  # dependency on this Pi's DNS being right).
  server = "100.106.109.16";

  # Alert after 2 failures in a row (~10 min - rides out a reboot or a
  # watchdog reset), remind every 6h while down, and say when it's back.
  alert = {
    type = "ntfy";
    failure-threshold = 2;
    success-threshold = 1;
    send-on-resolved = true;
    minimum-reminder-interval = "6h";
  };
in
{
  services.gatus = {
    enable = true;
    environmentFile = "/etc/ntfy.env";
    settings = {
      web.port = 8080;
      alerting.ntfy = {
        topic = "\${NTFY_TOPIC}";
        priority = 4;
      };
      endpoints = [
        {
          name = "jellyfin";
          group = "nixos-server";
          url = "http://${server}:8096/health";
          interval = "5m";
          client.timeout = "20s";
          conditions = [
            "[STATUS] == 200"
            "[BODY] == Healthy"
          ];
          alerts = [ (alert // { description = "Jellyfin /health failing"; }) ];
        }
        {
          name = "host (ssh)";
          group = "nixos-server";
          url = "tcp://${server}:22";
          interval = "5m";
          client.timeout = "20s";
          conditions = [ "[CONNECTED] == true" ];
          alerts = [
            (
              alert // { description = "nixos-server unreachable over Tailscale (frozen, off, or home offline)"; }
            )
          ];
        }
      ];
    };
  };
}
