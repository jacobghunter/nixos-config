#!/bin/sh
# OpenHome Home-button patch, made re-runnable: the version OpenHome writes
# truncates systemUi.js to 0 bytes when applied twice without a reboot.
#
# Deferred: run-parts (Homebrew Channel startup) only starts a background
# worker, which waits for webOS to finish booting and for the TV to be on
# before it patches and restarts sam. On 2026-12-10 the TV was switched off
# ~54 s into a boot while this script was still running inline; the power-off
# hung, the watchdog rebooted it (rebootByTimeout) and the Homebrew Channel
# came up in failsafe mode.
#
# Why it hung: stopping sam waits on AirPlay's LunaExecutable, which is in
# sam's cgroup and ignores SIGTERM, so systemd only SIGKILLs it after
# TimeoutStopUSec (90 s). Every `restart sam` left sam down for 90 s - inside
# the failsafe window, and long enough to stall a power-off. So sam gets 10 s
# to stop, then the rest of its cgroup is SIGKILLed (what systemd would do at
# 90 s anyway).
#
# Being outside the failsafe window, the worker has its own guard: a counter
# that's bumped before patching and cleared after. Three interrupted attempts
# in a row and it stops trying (toast on screen) until the counter is removed:
#   rm /var/lib/webosbrew/openhome-replace.tries
#
# Usage: replace.sh            - start the worker in the background (boot)
#        replace.sh --worker   - run in the foreground (log goes to stdout)

export PATH=/sbin:/usr/sbin:/bin:/usr/bin
F=/usr/lib/qml/KeyFilters/systemUi.js
TRIES=/var/lib/webosbrew/openhome-replace.tries
LOG=/tmp/openhome-replace.log

if [ "$1" != --worker ]; then
	setsid "$0" --worker </dev/null >>"$LOG" 2>&1 &
	exit 0
fi

# Only one worker at a time.
exec 9>/tmp/openhome-replace.lock
flock -n 9 || { echo "already running"; exit 0; }

log() { echo "$(date '+%F %T') $*"; }
toast() {
	luna-send -a webosbrew -n 1 luna://com.webos.notification/createToast \
		"{\"sourceId\":\"webosbrew\",\"message\":\"$1\"}" >/dev/null 2>&1
}
power_active() {
	timeout 10 luna-send -n 1 luna://com.webos.service.tvpower/power/getPowerState '{}' 2>/dev/null |
		grep -q '"state": *"Active"'
}
# Active for 5 checks in a row, 1 s apart. Waits as long as it takes: in
# standby this is one luna call every couple of seconds.
wait_active() {
	ok=0
	while [ $ok -lt 5 ]; do
		if power_active; then ok=$((ok + 1)); sleep 1; else ok=0; sleep 2; fi
	done
}

log "worker started"

tries=$(cat "$TRIES" 2>/dev/null || echo 0)
case $tries in '' | *[!0-9]*) tries=0 ;; esac
if [ "$tries" -ge 3 ]; then
	log "gave up: $tries interrupted attempts in a row (rm $TRIES to retry)"
	toast "<b>OpenHome</b><br/>Home button patch skipped after $tries interrupted boots."
	exit 1
fi

n=0
while [ ! -e /tmp/boot-done ] && [ $n -lt 300 ]; do sleep 1; n=$((n + 1)); done
[ -e /tmp/boot-done ] || log "no /tmp/boot-done after 300 s, going on anyway"
wait_active
sleep 10 # let apps launched at power-on settle
wait_active

echo $((tries + 1)) >"$TRIES"
sync

n=0
while grep -q " $F " /proc/mounts && [ $n -lt 10 ]; do umount "$F" || break; n=$((n + 1)); done
grep -q " $F " /proc/mounts && { log "can't unmount $F"; exit 1; }
sed "s|com.webos.app.home|io.github.devic021.openhome|g" "$F" >/tmp/hackfilters.js.new
[ -s /tmp/hackfilters.js.new ] || { log "sed produced an empty file"; exit 1; }
mv /tmp/hackfilters.js.new /tmp/hackfilters.js
mount --bind /tmp/hackfilters.js "$F"

# Last check right before the risky part: don't restart sam mid power-off.
wait_active
systemctl restart --no-block sam
# --no-block returns before the job starts; don't read the old "active".
n=0
while [ "$(systemctl is-active sam)" = active ] && [ $n -lt 5 ]; do sleep 1; n=$((n + 1)); done
n=0
while [ "$(systemctl is-active sam)" = deactivating ] && [ $n -lt 10 ]; do sleep 1; n=$((n + 1)); done
if [ "$(systemctl is-active sam)" = deactivating ]; then
	log "sam still stopping after 10 s, SIGKILLing its cgroup"
	systemctl kill -s SIGKILL sam
fi
n=0
while [ "$(systemctl is-active sam)" != active ] && [ $n -lt 60 ]; do sleep 1; n=$((n + 1)); done
state=$(systemctl is-active sam)
# The counter only tracks interrupted attempts, so clear it either way.
rm -f "$TRIES"
sync
[ "$state" = active ] || { log "patched, but sam is $state"; exit 1; }
log "done, sam back after restart"
