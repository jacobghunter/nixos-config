- hyprland right click context menu for (controlling visibility, sending to other workspaces, etc)
- outline special workspace differently

# Gaming / PC

- re-enable VRR on DP-1 (nixos-pc/modules/hyprland/pc.lua, `vrr = 2`) once a
  kernel update fixes it. Broke with linux-zen 7.0.10 -> 7.3.6 (2026-12):
  fullscreen games ~2fps on screen with VRR on. Test with `rebuild-boot` +
  reboot, vsync on, Caelestia game mode off. If still broken, report it to
  drm/amd (gitlab.freedesktop.org/drm/amd) with kernel versions + dmesg.

# Shell

- copy last command output?

# Repo management

# quick shell

- persona style sloppy box borders with jagged edges
- small rust application that sorts apps by usage for the launcher. maybe also handle the fzf with this as well?
- fzfable clipboard history

# Apps

- ~~Ghostty? Resizes better than kitty~~
- nixpkgs browser/installer
  - allows for a quick search for a package, then launches it as an app or in a terminal
  - github page preview in line (sorta like zen browser page previews?)
- firefox open new tab as child bind
- stop firefox password manager from being used at all
- swap file managers
- fix kitty ctrl+num bindings to property populate multi-line commands

# Tinty

- Fix kitty bar config with powerline, overwrite the background color

# Hyprland

- ~~Fix mouse forward and back to stick to the same monitor~~
- have 1-3 on monitor 1 and 4-6 on monitor 2 instead of 1-5 and 6-10
- configure it so the laptop config isnt bad
- tweak hyprglass
- fix hyprsplit
- fix fullscreen on scrolling layout?
- install more plugins from here: <https://github.com/szymon420699/awesome-hyprland-420>
- hy3 for 3 column dwindle on ultrawide
- factor out config stuff
- workspace/setup binds?
  - like one for zmk with a dev flake, one for website, etc. could combine hyprland layout with nix development flakes
  - gim-like command palette with super+:?
- super right click to add window rules dynamically?
- spotify specific special workspace and binds

# PC

- compiling vulkan shaders on all games
- set default apps for pdf, rdp, etc
- target certain browser windows like bitwarden to open floating?
  - maybe also steam menus?
- nautilus (gtk) theming as dark mode
- fix super+esc menu
- wayle special workspace highlight + swap on click
- KDE connect for easy sending of files/text? for laptop, phone, and pc

# Books

- calibre backups to server and sync for pc/laptop?

kef swap to usb:

```
The Local API Bypass

If waiting 20 minutes for standby isn't viable and you want to bypass the phone app entirely, you can force the switch over your local network using the speakers' REST API.

The easiest way to do this is with the pykefcontrol Python library. You can drop a quick script into your environment and bind it to a hyprland.conf shortcut or a ZMK macro, allowing you to instantly swap to the USB-C feed without moving your hands from the keyboard.

First, assign a static IP to your speakers in your router, then use a script like this:
Python

from pykefcontrol.kef_connector import KefConnector

# Replace with your speaker's reserved IP address
speaker = KefConnector("192.168.1.X")

# Instantly forces the input switch
speaker.source = "usb"

Want me to map out how to package pykefcontrol into a Nix flake?
```
