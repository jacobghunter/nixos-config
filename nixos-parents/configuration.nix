_:

{
  networking = {
    hostName = "nixos-parents";
  };

  # nixos-hardware's raspberry-pi-3 module needs generic-extlinux-compatible
  # (u-boot chainloading extlinux.conf), but their newer firmware.nix module
  # only stages u-boot.bin onto the sd-image when this is explicitly enabled
  # - it defaults to off, which silently produces an unbootable firmware
  # partition (no u-boot.bin, no `kernel=` line in config.txt).
  hardware.raspberry-pi.firmware.uboot.enable = true;

  sdImage.expandOnBoot = true;

  # Headless box: no display, no bluetooth. Same fix as nixos-printer - on
  # these Pi 3Bs NixOS froze ~12s into every boot (before wifi came up) until
  # the graphics and bluetooth drivers were kept from loading.
  boot.kernelParams = [ "module_blacklist=vc4,hci_uart,btbcm" ];

  # avahi (for `ssh jacob@nixos-parents.local`), users.users.jacob + its
  # authorized keys, services.openssh.enable, and nix.settings.trusted-users
  # all now come from shared/configuration.nix instead of being duplicated
  # here - that duplication is exactly what let the pi's authorized keys
  # drift out of sync with the shared list.
  services.openssh.settings = {
    PasswordAuthentication = false;
    PermitRootLogin = "no";
  };

  # Exit node + subnet router on the parents' network, so their LAN devices
  # (router admin page, printers, TVs) are reachable from the tailnet. Their
  # LAN is 192.168.0.0/24 - distinct from home's 192.168.1.0/24, so both
  # routes coexist. After the first deploy, run `sudo tailscale up` once, then
  # `sudo systemctl restart tailscaled-set` (see modules/tailscale), then
  # approve the route + exit node in the Tailscale admin console (and disable
  # key expiry for this machine).
  modules.tailscale = {
    enable = true;
    advertiseRoutes = [ "192.168.0.0/24" ];
    exitNode = true;
  };

  # No sudo password — local network only, quick bootstrap.
  security.sudo.wheelNeedsPassword = false;

  # sd-image-aarch64.nix ships a root user with an empty password by
  # default; lock it down since this box is reachable over wifi.
  users.users.root.hashedPassword = "!";

  system.stateVersion = "26.11";
}
