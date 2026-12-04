#!/data/data/com.termux/files/usr/bin/bash
# Fire TV Cube (gazelle, Fire OS 7 / PS7706) debloat.
# Disables packages for user 0 with `pm disable-user` -- fully reversible with undo.sh.
# Dry run by default. Run with --apply to actually disable.
#
# Kept on purpose: Appstore (updates
# Netflix/Disney+/Hulu/Spotify), Prime Video, account/identity services, keyboard,
# HDMI-CEC/IR device control, DIAL/casting, settings, OOBE (disabling bootloops).
#
# Requires: export ANDROID_ADB_SERVER_PORT=5038 and an authorized adb device.

set -u
export ANDROID_ADB_SERVER_PORT=${ANDROID_ADB_SERVER_PORT:-5038}
ADB="adb -s ${ADB_SERIAL:-emulator-5554}"
APPLY=0
[ "${1:-}" = "--apply" ] && APPLY=1

# --- Ads, promos, shopping ---
ADS=(
  com.amazon.ftvads.deeplinking        # ad deep-links on home screen
  com.amazon.hybridadidservice         # advertising ID
  com.amazon.sneakpeek                 # autoplaying previews/ads
  com.amazon.shoptv.client             # Amazon shopping
  com.amazon.shoptv.firetv.client      # Amazon shopping
  com.amazon.tv.acr                    # automatic content recognition (tracks what you watch)
  com.amazon.tv.website_launcher       # promo web shortcuts
)

# --- Amazon apps you don't use ---
APPS=(
  com.amazon.imdb.tv.android.app       # Freevee (discontinued)
  com.amazon.minitv.android.app        # Amazon miniTV
  com.amazon.bueller.music             # Amazon Music
  com.amazon.bueller.photos            # Amazon Photos
  com.amazon.gamehub                   # Luna / games hub
  com.amazon.spiderpork                # Amazon Luna
  com.amazon.ftv.screensaver           # Amazon ad screensaver (Aerial Views replaces it)
  com.amazon.ftv.profilepicker         # Fire TV profile picker
  com.amazon.tahoe                     # Amazon Kids
  com.amazon.tv.livetv                 # Live TV tab
  com.amazon.franktvinput              # Live TV input
  com.amazon.tv.localgallery           # local photo gallery
  com.amazon.cloud9                    # Silk browser
  com.amazon.avod                      # built-in Prime Video (crashes without Amazon launcher; use Android TV Prime Video)
)

# --- Alexa calling / messaging / business ---
ALEXA=(
  com.amazon.comms.knightmessaging     # Alexa messaging
  com.amazon.comms.starktachyon        # Alexa calling
  com.amazon.rtcsessioncontroller      # Alexa video calls
  com.amazon.a4b.mcc                   # Alexa for Business
  com.amazon.vizzini                   # Alexa voice assistant
  com.amazon.vizzini.ftvcds            # Alexa content
  com.amazon.alexamediaplayer.runtime.ftv
  com.amazon.alexa.externalmediaplayer.fireos
  com.amazon.alexa.datastore.app
  com.amazon.alexadirectivebrokerservice
  com.amazon.tv.alexaalerts
  com.amazon.tv.alexanotifications
  com.amazon.whad                      # Alexa multi-room audio
  com.amazon.whasettings
  com.amazon.wha.mediabrowserservice
)

# --- Stock home screen (Projectivy replaces it; HOME falls back to Settings' FallbackHome if Projectivy is removed) ---
HOME_SCREEN=(
  com.amazon.tv.launcher
  com.amazon.firehomestarter
)

# --- Tutorials, release notes, support ---
NAG=(
  com.amazon.tv.releasenotes
  com.amazon.tmm.tutorial
  com.amazon.storm.lightning.tutorial
  com.amazon.tv.csapp                  # customer support app
  com.android.traceur                  # System Tracing (developer tool)
)

# --- Updates (keep these off with an unlocked bootloader: an OTA can relock/brick) ---
OTA=(
  com.amazon.device.software.ota       # already disabled on this device
  com.amazon.device.software.ota.override
  com.amazon.tv.forcedotaupdater.v2
  com.amazon.tv.easyupgrade
)

# --- Telemetry (commonly disabled; re-enable with undo.sh if anything misbehaves) ---
TELEMETRY=(
  com.amazon.device.metrics
  com.amazon.tv.fw.metrics
  com.amazon.perfcollection
  com.amazon.wirelessmetrics.service
  com.amazon.dp.logger
  com.amazon.device.crashmanager
  com.amazon.device.logmanager
)

ALL=("${ADS[@]}" "${APPS[@]}" "${ALEXA[@]}" "${HOME_SCREEN[@]}" "${NAG[@]}" "${OTA[@]}" "${TELEMETRY[@]}")

$ADB get-state >/dev/null 2>&1 || { echo "adb device not reachable/authorized"; exit 1; }

for p in "${ALL[@]}"; do
  if ! $ADB shell pm path "$p" >/dev/null 2>&1; then
    echo "skip (not installed): $p"; continue
  fi
  if [ $APPLY = 1 ]; then
    printf '%s: ' "$p"; $ADB shell pm disable-user --user 0 "$p" 2>&1 | tail -1
  else
    echo "would disable: $p"
  fi
done

[ $APPLY = 1 ] || echo; [ $APPLY = 1 ] || echo "Dry run. Re-run with --apply to disable."
