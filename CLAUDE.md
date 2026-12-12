# nixos-config

Flake monorepo for Jacob's NixOS fleet plus notes for a few non-Nix devices.
**This repo is public** - never commit secrets, tokens, wifi credentials or
private keys. Secrets live in root-only files on the machines (see below).

## Hosts

Every host is a `nixosConfigurations.<name>` in `flake.nix`, which lists each
host's modules explicitly - there's no auto-import, so a new `.nix` file does
nothing until it's added there.

| Host | Hardware | Role |
|---|---|---|
| `nixos-server` | Dell OptiPlex 5000 SFF (i5-12500, UHD 770), x86_64. Static 192.168.1.167. | Always on. Jellyfin, Calibre-Web, homepage, attic cache, caddy, backup Pi-hole, Tailscale subnet router + exit node, nightly restic backups, Claude Code Remote Control. Builds for the Pis. |
| `nixos-pc` | x86_64 desktop | Hyprland, gaming. Often asleep - `wake-pc` on the server wakes it. |
| `nixos-laptop` | ThinkPad E15, x86_64 | Hyprland. Roams; only reachable when awake. |
| `nixos-wsl` | WSL on the PC | Rarely reachable. |
| `nixos-pihole` | Raspberry Pi 5, aarch64 | Primary Pi-hole DNS, backup subnet router/exit node. |
| `nixos-parents` | Raspberry Pi 3B, aarch64 | At the parents' house (192.168.0.0/24), Tailscale-only. Subnet router + exit node. |
| `nixos-printer` | Raspberry Pi 3B, aarch64 | Klipper/Moonraker/Mainsail for the Sovol SV06. |

`fire-cube/`, `lg-tv/`, `windows/` and `configs/` are notes, scripts and app
configs for devices Nix doesn't manage. `todo.md` is the backlog.

## Layout

- `<host>/` - host-specific `configuration.nix`, `home.nix`, `modules/`.
- `shared/configuration.nix` - every host (users, SSH keys, nix settings, attic substituter, GC).
- `shared/home-base.nix` - home-manager for every host incl. the Pis (shell, CLI tools, fleet SSH aliases, `rebuild`).
- `shared/home.nix` - home-manager for the non-Pi hosts (dev tools, Claude Code, neovim).
- `shared/graphical/` - laptop + pc only (Hyprland, desktop shells, apps). `modules.activeShell` picks the quickshell desktop.
- `shared/modules/` - opt-in modules used by several hosts (tailscale, pihole, attic-push, pi-wifi, ...).
- `hardware-configuration.nix` - generated; never edit (linters skip it too).

So a change in `shared/configuration.nix` hits all seven hosts; check which
hosts import a file in `flake.nix` before calling a change "small".

## Conventions

- Reusable modules expose `options.modules.<name>` with `lib.mkEnableOption`
  and wrap config in `lib.mkIf cfg.enable` (see `shared/modules/tailscale/tailscale.nix`).
  Hosts turn them on under `modules = { ... }`.
- Comments explain *why* - the failure that prompted it, hardware quirks,
  dates of incidents. Keep that style; don't strip existing comments.
- Formatting/linting: nixfmt + statix + deadnix (`statix.toml`). Claude Code
  runs them automatically after every `.nix` edit; the git-hooks.nix
  pre-commit hook runs them again on commit.
- Use the `nixos` MCP server to check package names and NixOS/home-manager
  option names instead of guessing.
- Commit messages: `feat: ...` / `fix: ...`, lowercase, short.
- Flakes only see files git knows about: `git add` new files before building.

## Secrets and imperative state

Never in git or the Nix store. Modules point at root-only files instead:
`/etc/cloudflare.env`, `/etc/atticd.env`, `/etc/ntfy.env`,
`/etc/homepage-dashboard-secrets.env`, `/etc/jellyfin-bitrate.env`,
`/media/storage/backups/restic-password`, `/root/.config/attic/config.toml`.
Don't read or print them. Pi wifi credentials are written by
`scripts/pi-image.sh`, never declared in Nix.

One-time manual steps (Tailscale login + route approval, attic login, etc.)
are documented in comments next to the relevant option - when adding
something similar, document its manual step the same way.

## Building and checking

```bash
# Build one host (aarch64 hosts build fine on the server via binfmt emulation)
nix build .#nixosConfigurations.<host>.config.system.build.toplevel
# What changed vs. what's running (the current machine only)
nvd diff /run/current-system result
# Fast check that a host still evaluates, without building
nix eval .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath
```

Build every host a change touches, not just one.

## Deploying

`rebuild` (defined in `shared/home-base.nix`) wraps nixos-rebuild:

- `rebuild` - switch this machine. `rebuild-boot` - activate on next boot.
- `rebuild <host>` - deploy over SSH. nixos-pc/nixos-server build on
  themselves; the Pis build on nixos-server and copy straight to the Pi.

`rebuild` always deploys from `~/nixos-config`, not from a worktree. If the
function isn't defined in your shell, run the nixos-rebuild command it would
(see `_nixos_deploy` in `shared/home-base.nix`).

Changes that can cut off remote access - networking, firewall, SSH, Tailscale,
users/keys, boot - go out with `nixos-rebuild test` first (not persistent: a
reboot rolls back), then `switch` once access is confirmed. This matters most
for nixos-parents, which nobody can physically reach. Caddy's `public*` vhosts
are internet-facing; treat changes there as security-relevant.

## Working from Remote Control sessions (on nixos-server)

Phone sessions run on nixos-server via `modules.claude-remote`. Workflow:

1. Work on a branch, never on `main`. On-demand sessions are already in their
   own worktree on their own branch; the pre-created session sits in
   `~/nixos-config` on `main`, so `git switch -c <branch>` there first.
2. Make the change, build every affected host, show the `nvd diff` for the server.
3. Commit, `git push -u origin <branch>`, `gh pr create`. Jacob reviews and
   merges on GitHub - don't merge PRs or push to `main` yourself.
4. After the merge: `git -C ~/nixos-config pull --ff-only`, then deploy with
   `rebuild <host>` (asks for approval).

The server's services (Jellyfin, Calibre-Web, caddy, attic, Pi-hole,
Tailscale, ...) are meant to be always running. Don't stop, disable, mask or
kill them - `systemctl restart` is the only way to touch one, and only when
you need to. Stopping a service and leaving it down is never okay.

Restarting `claude-rc-*` units kills the sessions running in them, so the
module sets `restartIfChanged = false`; changes to it apply on the next
`sudo systemctl restart claude-rc-<name>`, which Jacob runs.
