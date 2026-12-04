# Fire TV Cube (3rd gen, rooted Fire OS)

Not managed by Nix — notes and backups so the setup can be redone or undone.

- Fire TV Cube 3rd gen (`gazelle`), Fire OS 7.7.0.6 (`PS7706/5106`, Android 9),
  32-bit userspace (`armeabi-v7a` only)
- Bootloader unlocked, rooted with Magisk (Termux gets `su` without a prompt)
- IP `192.168.1.190`, plugged into the Onkyo TX-SR393 → LG B4 input HDMI 3
- SSH into Termux: `ssh cube` (alias in `shared/home-base.nix`)

## Gotchas

- Port 22 is an iptables redirect to Termux's sshd on 8022 that only appears
  late in boot. If `ssh cube` is refused, `ssh -p 8022 cube` works as soon as
  Termux is up.
- adb from Termux: port 5037 is taken by something that answers "device
  offline", so run the server on 5038 and use the `emulator-5554` transport
  (`127.0.0.1:5555` never authorizes):
  `export ANDROID_ADB_SERVER_PORT=5038; adb -s emulator-5554 shell …`
- **Keep the UI at 1080p.** Output is 2160p60, but the UI must stay
  `wm size 1920x1080` at density 320. At native 3840x2160/640 dpi
  `system_server` crash-loops every ~80 s ("Canvas: trying to draw too large
  bitmap" from the home app's starting window) and the screen never comes up.
  Fix: `wm size 1920x1080; wm density reset`. Leave Projectivy's "4K UI
  rendering" off.
- **Tailscale must stay ≤ 1.94.x.** Builds with Go ≥ 1.26 crash at launch: Fire
  OS 7's seccomp filter blocks arm syscall 422 (`futex_time64`). 1.94.2 (Go
  1.25) is installed from pkgs.tailscale.com and excluded from Aurora updates.
- Most Fire TV settings screens need Amazon's signature permission
  `LAUNCHER_SETTINGS`, so only root/adb can open them (see Shortcuts below).
- The Onkyo must be in HDMI **Enhanced** mode for 4K60 4:4:4/12-bit/Dolby
  Vision: hold BD/DVD on the front panel and press ON/STANDBY to toggle.
  Standard mode limits 4K60 to 4:2:0 8-bit and the Cube falls back to 1080p.

## Magisk modules

- `amzn_local_adb_fix` — makes local adb (Termux → `emulator-5554`) work. Keep.
- `magisk-tailscaled` (anasfanani) was installed and running a second,
  never-logged-in Tailscale alongside the app; removed 2026-12-02 (its
  `uninstall.sh` cleaned `/data/adb/tailscale` and `service.d`).
- `/data/adb/service.d/termux-sshd.sh` is part of the sshd/port-22 setup. Keep.

## CoreELEC (not installed yet)

Official support since CE-NO 22 (dtb `t7_pop1-g_amazon_3rd_gen_cube.dtb`);
USB boot or eMMC dual-boot. Install steps are in the XDA thread linked from
the [CoreELEC forum thread](https://discourse.coreelec.org/t/firetv-3rd-gen-cube-soc-t7-pop1-g-a311d2-variant/59617).
`~/Downloads/coreelec/` has the RC2 Generic image and a ready-to-write copy
with the Cube's dtb already set as `dtb.img`. Related tools from Pro-me3us
(the unlock dev): `fire_remote_ir_programmer` (Fire remote IR codes, e.g.
power-on from CE) and the CE addon `script.firecube.toolbox`. Their
`CommandCraft` app is just an adb-command manager and isn't needed.

## Boot (`termux-boot/start-sshd`)

Termux:Boot (GitHub build, must match the GitHub Termux's signature) runs
`~/.termux/boot/start-sshd`: wake lock, sshd, and 60 s later re-disables Alexa
(Fire OS re-enables `com.amazon.vizzini` every boot; its persistent process
still runs, only its features are off — a Magisk module replacing its APK
would be needed to stop it entirely). Termux and Termux:Boot are on the
deviceidle whitelist and `stay_on_while_plugged_in=7`.

## Home screen

- **Projectivy Launcher** (Play Store via Aurora) is Home. The Amazon launcher
  and `com.amazon.firehomestarter` are disabled so Home resolves straight to
  it; its accessibility "override launcher" is also on as a fallback. This
  removes Fire OS's top-level Settings menu (it lives in the Amazon launcher).
- One row, **Apps** (default category, manual list): Disney+, Hulu, Moonlight,
  Netflix, Prime Video, SmartTube, Spotify, Steam Link, Tailscale. The automatic
  TV Apps / Mobile Apps rows are hidden (Edit categories → Visible).
- Settings export: `projectivy/*.plbackup` (Projectivy → Projectivy settings →
  Manage settings → Import).

## Shortcuts (Fire TV settings)

The Shortcuts row holds Termux:Widget pinned shortcuts. Each script in
`shortcuts/tasks/` runs `su -c am start -n com.amazon.tv.settings.v2/…`
(Display & Sounds, Network, Applications, My Fire TV, Remotes & Bluetooth,
Preferences) or Equipment Control (`com.amazon.tv.devicecontrolsettings`).
Icons are `shortcuts/icons/<name>.png` (Material icons, rendered from the
`.svg` with `rsvg-convert -w 192`). To restore: copy to `~/.shortcuts/tasks`
and `~/.shortcuts/icons` in Termux, then pin each via
`am start -n com.termux.widget/.TermuxCreateShortcutActivity` → `tasks/`.
Icons are fixed at pin time; re-pin after changing one.

## Apps

- Streaming apps (Netflix, Disney+, Hulu, Spotify) **must stay the Amazon
  Appstore builds** — Aurora shows Netflix's Play build as "app not supported"
  on this device. The Amazon Appstore stays enabled (icon hidden) so they keep
  updating. Their APKs, plus the Appstore and old Prime Video, are in
  `apk-backup/` (git-ignored, 209 MB; also on the Cube in
  `~/amazon-apk-backup`): `adb install apk-backup/<pkg>/*.apk`.
- **Prime Video** is the Android TV build (`com.amazon.amazonvideo.livingroom`,
  via Aurora). The built-in `com.amazon.avod` only works inside the Amazon
  launcher and is disabled.
- **Aurora Store** (F-Droid, anonymous login) installs everything else.
  Auto-updates are on, with Tailscale and the four Amazon streaming apps in its
  `ignored_update` table (set directly in its Room DB with `sqlite3`; chown the
  file back to Aurora's uid afterwards).
- From GitHub releases: SmartTube (armeabi-v7a), Moonlight, Termux:Boot,
  Termux:Widget. Steam Link and Projectivy via Aurora.
- Screensaver: **Aerial Views** (`screensaver_components` set to
  `com.neilturner.aerialviews/.ui.screensaver.DreamActivity`), all overlay slots
  `EMPTY` and the bottom gradient off so nothing static sits on the OLED.

## Debloat (`debloat/`)

`debloat.sh` (dry run by default, `--apply` to run, via adb from Termux)
disables ads/ACR, unused Amazon apps, Alexa, the Amazon home screen, tutorials,
OTA updaters and telemetry with `pm disable-user` (reversible). `undo.sh`
re-enables everything except the OTA updaters (`--include-ota` for those).
Keep the OTA updaters off: an update could relock the bootloader.

Fire OS privacy (Preferences → Privacy Settings): Device Usage Data, Collect
App Usage Data and Interest-based Ads are off.

## Display / audio (Fire OS)

Video Resolution Auto (up to 4K), Match Original Frame Rate on, Colour Depth
"Up to 12 bits" (SDR UI still outputs 8-bit; HDR switches up), Colour Format
Auto, Calibrate Display "No Scale", Dynamic Range Adaptive, Game Mode/ALLM Auto,
Super Resolution off. Audio: Surround "Best Available" (bitstream to the
receiver), Volume Leveler and Dialogue Enhancer off. TV picture settings for
this input are in `../lg-tv/README.md`.
