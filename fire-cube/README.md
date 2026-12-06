# Fire TV Cube (3rd gen, rooted Fire OS)

Not managed by Nix — notes and backups so the setup can be redone or undone.

- Fire TV Cube 3rd gen (`gazelle`), Fire OS 7.7.0.6 (`PS7706/5106`, Android 9),
  32-bit userspace (`armeabi-v7a` only)
- Bootloader unlocked, rooted with Magisk (Termux gets `su` without a prompt)
- IP `192.168.1.190`, plugged into the Onkyo TX-SR393 → LG B4 input HDMI 3
- SSH: `ssh cube` (alias in `shared/home-base.nix`) reaches Termux on Fire OS
  or root on CoreELEC. Each OS has its own host key; both are in
  `~/.ssh/known_hosts` as `cube` lines, so add the other one by hand on a new
  machine (`ssh-keyscan -t ed25519 192.168.1.190`, swap the IP for `cube`).
  CoreELEC's key login uses `/storage/.ssh/authorized_keys`.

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
- **No picture after leaving CoreELEC:** Fire OS boots fine (ping/ssh work,
  `sys.boot_completed=1`) but the Onkyo stays locked onto CoreELEC's old HDMI signal.
  Power-cycle the receiver. A Kodi power-off also leaves the Cube in standby, which
  the Bluetooth Fire remote can't wake from, so pull its power.
- **Remote power button does nothing in Fire OS** while Equipment Control
  has no devices: Fire OS hands KEYCODE_POWER to `com.amazon.tv.devicecontrol`
  (`FireTVKeyPolicyManager: DC is enabled`), whose device list is empty
  (`DCS_SHARED_CAPABILITIES=[]`), so the key is swallowed. Fix: run Equipment
  Control setup for the LG + Onkyo (the shortcut). It also programs the remote's
  IR, which CE's IR wake from standby needs.
- The Onkyo must be in HDMI **Enhanced** mode for 4K60 4:4:4/12-bit/Dolby
  Vision: hold BD/DVD on the front panel and press ON/STANDBY to toggle.
  Standard mode limits 4K60 to 4:2:0 8-bit and the Cube falls back to 1080p.

## Magisk modules

- `amzn_local_adb_fix` — makes local adb (Termux → `emulator-5554`) work. Keep.
- `magisk-tailscaled` (anasfanani) was installed and running a second,
  never-logged-in Tailscale alongside the app; removed 2026-12-02 (its
  `uninstall.sh` cleaned `/data/adb/tailscale` and `service.d`).
- `/data/adb/service.d/termux-sshd.sh` is part of the sshd/port-22 setup. Keep.

## CoreELEC (dual-boot)

Installed 2026-12-05: CoreELEC 22.0-Piers_rc1, eMMC dual-boot. It lives in a
folder on Fire OS's `data` partition (`boot=FOLDER=/dev/data`, mounted as
`/flash` and `/storage`), so a Fire OS factory reset or `/data` wipe deletes it.
Same IP as Fire OS; `ssh cube` lands as root (see top).

Setup done over SSH, Kodi driven through its JSON-RPC on `127.0.0.1:9090`:

- SSH key-only: `/storage/.cache/services/sshd.conf` has
  `SSH_ARGS="-o PasswordAuthentication=no -o KbdInteractiveAuthentication=no"`
  (sshd.service only reads `SSH_ARGS`; the `SSHD_DISABLE_PW_AUTH` flag is for
  the settings UI). Key in `/storage/.ssh/authorized_keys`.
- Samba off (`/storage/.cache/services/samba.disabled`): it shipped with
  `SAMBA_SECURE="false"`, i.e. anonymous read/write to Kodi's userdata from the LAN.
- Jellyfin: the **Jellyfin for Kodi** add-on (`plugin.video.jellyfin`, add-on
  playback mode) from the official repo zip
  `https://kodi.jellyfin.org/py3/repository.jellyfin.kodi.zip`. The repo's
  URLs 404 for curl: they only redirect to `py3/` for a Kodi user agent. It
  finds `nixos-server` (`http://192.168.1.167:8096`) by autodiscovery; sign in
  with a Jellyfin user from the TV (Quick Connect works, signed in as `jacob`).
  If the first-run login gets cancelled, `systemctl restart kodi` brings it
  back - the add-on's "Update password" entry crashes until a server is saved.
- Audio: HDMI multichannel PCM at 5.1, passthrough on (HDMI device) so
  AC3/E-AC3/DTS/TrueHD/DTS-HD go to the Onkyo as bitstream.
- Video left at defaults: GUI 2160p60, refresh rate switching on start/stop.
- Dolby Vision: CE loads Fire OS's own `dovi.ko` from `/android/vendor`
  (`/sys/class/amdolby_vision/ko_info` says "FEL Supporter"), so profile 7
  FEL remuxes play with the enhancement layer. TV-Led mode (right for the LG).
  The Onkyo passes the B4's DV/HDR10/HLG EDID through (`/sys/class/amhdmitx/amhdmitx0/dv_cap`)
  as long as it's in Enhanced mode (see Gotchas). Jellyfin add-on direct-plays
  over HTTP (HEVC transcoding off, max bitrate unlimited); wifi 6 at ~700-960
  Mbit/s is enough for remuxes, ethernet isn't plugged in.
  Verified 2026-12-05 with 1917 (P7 FEL): kodi.log `OpenDecoder DOVI: ...
  full enhancement layer`, dmesg `enable_fel 1` and two `amvdec_h265`
  instances, output 2160p23.976 `EOTF: DV-Std` (`/sys/class/amhdmitx/amhdmitx0/config`).
  MEL rips (e.g. The Batman) log `minimum enhancement layer` and a stream of
  `DOLBY_BYPASS_EL` - expected, the EL carries nothing.
- **HPD lock** (`/storage/.config/autostart.sh`: `echo hpd_lock1 >
  /sys/class/amhdmitx/amhdmitx0/debug`). The Onkyo drops HDMI hotplug for ~1 s
  on every mode change; without the lock hdmitx falls back to 720p60, Kodi
  ignores the replug ("HDMI DRM connector is not ready") and playback stays
  720p60. Symptom: `cat /sys/class/display/mode` says 720p60hz.
- Language English (US) (`resource.language.en_us`, installed from the Kodi repo).
- Skin: **Arctic Fuse 3** from jurialmunkey's repo
  (`https://jurialmunkey.github.io/repository.jurialmunkey/`). Needs
  Settings → Add-ons → Update mode "Any repositories" (`addons.updatemode=1`),
  otherwise Kodi resolves `script.skinvariables` from the official repo
  (2.1.33) and the install fails with "dependency on script.skinvariables
  version 2.3.15 could not be satisfied". Its startup script throwing "Unable
  to load special://skin/shortcuts/skinvariables-splash.json" just means the
  skin got switched back to Estuary (the "Keep this change?" dialog defaults to No).
- Device name `cube`.

Official support since CE-NO 22 (dtb `t7_pop1-g_amazon_3rd_gen_cube.dtb`);
USB boot or eMMC dual-boot. Install steps are in the XDA thread linked from
the [CoreELEC forum thread](https://discourse.coreelec.org/t/firetv-3rd-gen-cube-soc-t7-pop1-g-a311d2-variant/59617).
`~/Downloads/coreelec/` has the RC2 Generic image and a ready-to-write copy
with the Cube's dtb already set as `dtb.img`. Related tools from Pro-me3us
(the unlock dev): `fire_remote_ir_programmer` (Fire remote IR codes, e.g.
power-on from CE) and the CE addon `script.firecube.toolbox`. Their
`CommandCraft` app (an adb-command manager) is installed, see Apps.

**Switching OS.** u-boot picks the OS during the ~1 s green LED at power-on,
from `env.txt` on `vendor_boot` (mounted on Fire OS at `/mnt/vendor_boot`).
All three `uboot_cmd1/2/3` lines are empty, so it defaults to Fire OS; the
toolbox's "Set boot order" writes `run coreelec` / `run storeboot` there.
To get into CE: the CommandCraft tile at the start of the Shortcuts row →
COREELEC. To get back: Kodi **Reboot** (lands on the Fire OS default). Not
Power off - see the no-picture gotcha.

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
The first tile, **CommandCraft**, opens `com.prome3us.commandcraft` (reboot
to CoreELEC/Fire OS/TWRP/...); its icon is Material `restart_alt`. Pinned
shortcuts are appended near the end of the row and the order isn't in
Projectivy's prefs, so move it with the remote (hold OK on the tile → Move).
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
- **Prime Video** is the Android TV build (`com.amazon.amazonvideo.livingroom`),
  patched with [morphe-androidtv-patches](https://github.com/ajstrick81/morphe-androidtv-patches)
  to skip ads: 6.24.7 (`6.24.7+v16.0.0.332-allAbis`) with patches v1.63.0,
  installed 2026-12-05. Only the versions listed in that repo are supported (newer
  ones are not), so it's pinned in Aurora's ignore list. To redo it: get the
  Android TV `.apkm` of a supported version from APKMirror, then in Morphe
  Manager (≥ 2.5.0, on the phone) add the source
  `https://morphe.software/add-source?github=ajstrick81/morphe-androidtv-patches`,
  turn **off** "Optimize for device architecture" (the phone is arm64 and would
  strip the `armeabi-v7a` libs the Cube needs), apply the default patches (Skip
  ads + Disable auto-updates, not Clone) and *save* the APK. On the Cube:
  `pm uninstall` the old one (signatures differ, so you have to sign in again), then
  install by piping it in: `cat x.apk | su -c "pm install -S <size>"` (worked
  2026-12-05; see the sideload note below for the path form failing). The previous
  stock 6.24.15 splits are in `~/pv-6.24.15-backup` on the Cube. The built-in
  `com.amazon.avod` only works inside the Amazon launcher and is disabled.
- **Aurora Store** (F-Droid, anonymous login) installs everything else.
  Auto-updates are on, with Tailscale, the four Amazon streaming apps and the
  patched Prime Video in its `ignored_update` table (set directly in its Room DB with `sqlite3`; chown the
  file back to Aurora's uid afterwards).
- From GitHub releases: SmartTube (armeabi-v7a), Moonlight, Termux:Boot,
  Termux:Widget, and CommandCraft (`com.prome3us.commandcraft`) from
  Pro-me3us/CommandCraft's `gazelle` release (`raven` is the 2nd-gen Cube
  build). Steam Link and Projectivy via Aurora.
- Sideload with local adb, not `su -c pm install`: the latter fails with
  "Failure calling service package: Failed transaction (2147483646)"
  (2026-12-05), while `adb -s emulator-5554 install -r <apk>` works.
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
