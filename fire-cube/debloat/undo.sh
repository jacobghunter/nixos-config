#!/data/data/com.termux/files/usr/bin/bash
# Re-enable everything debloat.sh disables (except the OTA updaters, unless --include-ota).
set -u
export ANDROID_ADB_SERVER_PORT=${ANDROID_ADB_SERVER_PORT:-5038}
ADB="adb -s ${ADB_SERIAL:-emulator-5554}"

# Pull the package list straight out of debloat.sh so the two never drift.
PKGS=$(grep -oE '^\s+com\.[a-z0-9_.]+' "$(dirname "$0")/debloat.sh" | tr -d ' ')
if [ "${1:-}" != "--include-ota" ]; then
  PKGS=$(echo "$PKGS" | grep -vE 'software\.ota|forcedotaupdater|easyupgrade')
fi

for p in $PKGS; do
  printf '%s: ' "$p"; $ADB shell pm enable "$p" 2>&1 | tail -1
done
