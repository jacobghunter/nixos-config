{ pkgs, ... }:

{
  # Power nixos-server back on if it's ever left off (shut down, or a reboot
  # that ended powered down). Its BIOS has Wake on LAN = LAN Only and Deep
  # Sleep off; WoL is a LAN broadcast that doesn't cross Tailscale, so from
  # away: `ssh nixos-pihole wake-server`. Doesn't help a hung box - that's
  # the server's hardware watchdog.
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "wake-server" ''
      ${pkgs.wakeonlan}/bin/wakeonlan -i 192.168.1.255 08:92:04:dc:66:bf
    '')
  ];

  networking = {
    hostName = "nixos-pihole";
  };

  # nixos-hardware's raspberry-pi-5 module needs generic-extlinux-compatible
  # (u-boot chainloading extlinux.conf), but their newer firmware.nix module
  # only stages u-boot.bin onto the sd-image when this is explicitly enabled
  # - it defaults to off, which silently produces an unbootable firmware
  # partition (no u-boot.bin, no `kernel=` line in config.txt).
  hardware.raspberry-pi.firmware.uboot.enable = true;

  # sd-image-aarch64 pulls in the generic aarch64 initrd module list (e.g.
  # dw-hdmi, for other SoCs), which linux-rpi doesn't build, so the initrd's
  # module closure fails. nixos-hardware's raspberry-pi-3 module carries this
  # same overlay; its raspberry-pi-5 module doesn't.
  nixpkgs.overlays = [
    (_final: super: {
      makeModulesClosure = x: super.makeModulesClosure (x // { allowMissing = true; });
    })
  ];

  # avahi (for `ssh jacob@nixos-pihole.local`), users.users.jacob + its
  # authorized keys, services.openssh.enable, and nix.settings.trusted-users
  # all now come from shared/configuration.nix instead of being duplicated
  # here - that duplication is exactly what let the pi's authorized keys
  # drift out of sync with the shared list.
  services.openssh.settings = {
    PasswordAuthentication = false;
    PermitRootLogin = "no";
  };

  # Backup for nixos-server's Tailscale role: the same subnet route (Tailscale
  # fails over between nodes advertising one automatically) and a second exit
  # node at home. After the first deploy, run `sudo tailscale up` once, then
  # `sudo systemctl restart tailscaled-set` (the `up` wipes the advertised
  # route/exit node - see modules/tailscale), then
  # approve the route + exit node in the Tailscale admin console (and disable
  # key expiry for this machine).
  modules.tailscale = {
    enable = true;
    advertiseRoutes = [ "192.168.1.0/24" ];
    exitNode = true;
  };

  # No sudo password — local network only, quick bootstrap.
  security.sudo.wheelNeedsPassword = false;

  # sd-image-aarch64.nix ships a root user with an empty password by
  # default; lock it down since this box is reachable over wifi.
  users.users.root.hashedPassword = "!";

  system.stateVersion = "25.05";
}
