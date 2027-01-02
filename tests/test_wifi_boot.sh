#!/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Offline checks for Wi-Fi at startup: the radio decision loop, the app's save command and
# the service's boot gate, USB trace and saved-setting restore. No Android program is started.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
fail() { echo "FAIL: $*" >&2; exit 1; }
mkdir "$T/java" "$T/data" "$T/usb" "$T/classes" "$T/app" "$T/app/bin" "$T/stub" "$T/proc"

# Early Android 4.4 toolbox rm stops at the first missing file with -f. The unit's own toolbox
# does not, but other builds are unchecked: nothing safety-relevant may depend on it.
TP=$T # A PATH entry cannot hold a drive colon.
if command -v cygpath >/dev/null 2>&1; then TP=$(cygpath -u "$T"); fi
REAL_RM=$(command -v rm)
cat > "$T/stub/rm" <<EOF
#!/bin/sh
[ "\$1" = -f ] || exec "$REAL_RM" "\$@"
shift
for f; do
    [ -e "\$f" ] || exit 0
    "$REAL_RM" -f "\$f"
done
EOF
chmod +x "$T/stub/rm"

# 1. Radio decision loop against simulated Binder states.
javac --release 8 -d "$T" "$ROOT/native/WifiBoot.java" "$ROOT/tests/WifiBootTest.java"
java -cp "$T" WifiBootTest "$T/java" > "$T/trace"

# 2. The save command the app sends as root: only the confirmed Wi-Fi switch can arm.
SDK=${ANDROID_HOME:-${ANDROID_SDK:-}}
JAR="$SDK/platforms/android-30/android.jar"
[ -f "$JAR" ] || JAR=$(ls "$SDK"/platforms/android-*/android.jar 2>/dev/null | tail -1)
[ -n "$JAR" ] || fail "Android platform jar not found; set ANDROID_HOME"
case "${OS:-}$(uname -s)" in *Windows*|*MINGW*|*MSYS*|*CYGWIN*) SEP=';' ;; *) SEP=: ;; esac
javac --release 8 -nowarn -Xlint:-options -cp "$JAR" -d "$T/classes" \
    "$ROOT/native/app/src/com/nemesis/ndev/Ndev.java" "$ROOT/tests/NdevSaveTest.java"
(cd "$T/classes" && java -cp ".$SEP$JAR" com.nemesis.ndev.NdevSaveTest) | tr -d '\r' |
    sed -e "s#/data/nemesis/ndev#$T/save#g" -e "s#/proc/sys/kernel/random/boot_id#$T/saveboot#g" > "$T/cmds"
[ "$(wc -l < "$T/cmds")" -eq 3 ] || fail "expected three save commands"
while IFS= read -r cmd; do
    [ "${#cmd}" -gt 100 ] && [ "${#cmd}" -le 700 ] || fail "save command size ${#cmd}"
done < "$T/cmds"
save() { PATH="$TP/stub:$PATH" sh -c "$(sed -n "${1}p" "$T/cmds")" || fail "save command $1 failed"; }
echo bootA > "$T/saveboot"
save 1
grep -qx wifi=0 "$T/save/settings" && [ ! -e "$T/save/wifi.armed" ] || fail "stale screen armed Wi-Fi"
save 2
grep -qx wifi=1 "$T/save/settings" && [ "$(cat "$T/save/wifi.armed")" = bootA ] || fail "switch did not arm"
echo bootB > "$T/saveboot"
save 1
grep -qx wifi=1 "$T/save/settings" && [ "$(cat "$T/save/wifi.armed")" = bootA ] || fail "other save moved the stamp"
[ "$(wc -l < "$T/save/settings")" -eq 12 ] || fail "settings keys"
# Switching off during a check only disarms: the check keeps its own markers.
touch "$T/save/wifi.run" "$T/save/wifi.pending"
save 3
grep -qx wifi=0 "$T/save/settings" && [ ! -e "$T/save/wifi.armed" ] || fail "switch off not saved"
[ -e "$T/save/wifi.run" ] && [ -e "$T/save/wifi.pending" ] || fail "switch off took a live check's markers"
# With no check running it also clears a pause, so off and on allows another try.
save 2
rm "$T/save/wifi.run"
save 3
[ ! -e "$T/save/wifi.armed" ] && [ ! -e "$T/save/wifi.pending" ] || fail "switch off left markers"
save 2
save 3
[ ! -e "$T/save/wifi.armed" ] || fail "switch off kept the stamp when no pause existed"

# 3. Service side, with stand-ins for every Android program.
sed '/^case "\$1" in$/,$d' "$ROOT/svc/ndevd.sh" > "$T/functions"
export NDEV_PATH="$TP/stub:$PATH" NDEV_DATA_DIR="$T/data" NDEV_BOOT_FILE="$T/boot" NDEV_APP_DIR="$T/app"
export NDEV_APP_PROCESS="$T/worker" NDEV_GETPROP=prop NDEV_LOG_BIN=true NDEV_UPTIME="$T/uptime"
export NDEV_SETTINGS="$T/settings" NDEV_LOGCAT="$T/logcat" NDEV_DMESG="$T/dmesg" NDEV_DUMPSYS="$T/dumpsys"
export NDEV_PROC="$T/proc"
cat > "$T/worker" <<'EOF'
#!/bin/sh
t=${0%/*}
[ "$2" = WifiBoot ] && [ -f "$3/wifi.run" ] && [ ! -e "$3/wifi.stop" ] && [ "$4" = 300 ] || exit 1
# The saved hotspot value must be recorded before anything can stop the hotspot.
[ "$(cat "$t/ap_on")" != 1 ] || [ -e "$3/wifi_ap_owned" ] || exit 1
echo launched >> "$3/calls"
[ ! -e "$t/unconfirmed" ] || : > "$3/wifi.pending"
cat "$t/script"
# Android saves the hotspot as off inside the stop call.
if grep -q 'request projection AP off' "$t/script"; then echo 0 > "$t/ap_on"; fi
echo 'runtime stack line' >&2
cat "$3/wifi.run" > "$t/run_pid"
EOF
cat > "$T/settings" <<'EOF'
#!/bin/sh
t=${0%/*}
echo x >> "$t/settings_calls"
[ ! -e "$t/data/wifi.run" ] || : > "$t/beside_check"
case "$1 $2 $3" in
    "get global wifi_ap_on") cat "$t/ap_on" 2>/dev/null || { echo "Can't read key" >&2; echo null; } ;;
    "put global wifi_ap_on") [ -e "$t/put_fail" ] || echo "$4" > "$t/ap_on" ;;
esac
exit 0 # The unit's tool exits 0 whatever happens.
EOF
for tool in logcat dmesg dumpsys; do
    printf '#!/bin/sh\necho "%s $*"\n' "$tool" > "$T/$tool"
done
cat > "$T/app/bin/ndev-tools.sh" <<'EOF'
#!/bin/sh
n=$(cat "${0%/*}/polls" 2>/dev/null)
echo "x$n" > "${0%/*}/polls"
echo "#Network"
if [ "${#n}" -ge "$(cat "${0%/*}/address_after")" ]; then echo "Wi-Fi IPv4|10.0.0.7"; else echo "Wi-Fi IPv4|none"; fi
EOF
chmod +x "$T/worker" "$T/settings" "$T/logcat" "$T/dmesg" "$T/dumpsys" "$T/app/bin/ndev-tools.sh"
echo installed > "$T/boot"
echo '42.75 21.34' > "$T/uptime"
echo 1 > "$T/ap_on"

printf 'wifi=1\nadb_tcp=1\nwifi=1\n' > "$T/data/settings"
echo earlier > "$T/data/wifi.armed"
touch "$T/data/wifi.pending"
PATH="$TP/stub:$PATH" sh "$ROOT/scripts/post.sh" 2>/dev/null
[ "$(cat "$T/data/settings")" = "wifi=0
adb_tcp=1
adb_usb=0
open_on_boot=0
logcat_big=0
record_logs=0
stay_awake=0
mute_shot=0
ccnc_style=1
welcome_seen=0
record_cap_mb=0
record_cap_min=0" ] || fail "update kept the Wi-Fi choice or lost a setting"
[ ! -e "$T/data/wifi.armed" ] && [ ! -e "$T/data/wifi.pending" ] || fail "update kept Wi-Fi markers"

. "$T/functions"
set +eu # The service runs without errexit; assertions below are explicit.
prop() {
    case "$1" in
        sys.boot_completed) echo "$ready" ;;
        persist.service.adb.tcp.enable) echo "$adb" ;;
    esac
}
usb_root() { [ "$usb" = yes ] || return 1; echo "$T/usb"; }
sleep() { [ "$usb" != late ] || usb=yes; }
attempt() { wifi_boot; wait; }
arm() { echo "$1" > "$D/wifi.armed"; echo wifi=1 > "$S"; }
fresh() {
    rm -rf "$T/usb" "$D/calls" "$T/app/bin/polls"
    mkdir "$T/usb"
}
calls() { [ "$({ wc -l < "$D/calls"; } 2>/dev/null || echo 0)" -eq "$1" ] || fail "$2: expected $1 launches"; }
log() { grep -Fxq "$1" "$T/usb"/nDev-WiFi-*/wifi.log 2>/dev/null || fail "trace lacks: $1"; }
nolog() { ! grep -Fq "$1" "$T/usb"/nDev-WiFi-*/wifi.log 2>/dev/null || fail "trace has: $1"; }
ap() { [ "$(cat "$T/ap_on")" = "$1" ] || fail "$2: saved hotspot value is not $1"; }
reason() { [ "$(cat "$D/wifi.reason" 2>/dev/null)" = "$1" ] || fail "reason '$(cat "$D/wifi.reason")' instead of '$1'"; }
ready=1; usb=yes; adb=1
echo 9 > "$T/app/bin/address_after"
printf 'client=3 ap=11\nalready enabled\n' > "$T/script"

# Every line the radio helper can end with has a plain sentence; progress lines have none.
echo wifi=1 > "$S"
{
    grep -o 'return "[^"]*"' "$ROOT/native/WifiBoot.java" | sed -e 's/^return "//' -e 's/"$//'
    echo 'no Wi-Fi service'; echo 'stopped: IllegalStateException'
    echo 'controller failed'; echo 'saved hotspot setting unreadable'
} > "$T/results"
[ "$(wc -l < "$T/results")" -gt 20 ] || fail "did not find the helper's results"
while IFS= read -r line; do
    why=""; wifi_outcome "$line"
    [ -n "$why" ] || fail "no plain reason for: $line"
done < "$T/results"
reason "The saved hotspot setting could not be read."
for line in 'boot check' 'client=1 ap=13' 'request client on' 'saved hotspot setting: on' 'projection clients=0'; do
    why=""; wifi_outcome "$line"
    [ -z "$why" ] || fail "progress taken for a result: $line"
done
rm "$D/wifi.reason"

# The switch only arms. Nothing runs in the boot where it was saved, or without a stamp.
fresh
BOOT_ID=b1; arm b1; attempt; calls 0 "armed during this boot"
reason "Waiting for the next restart."
BOOT_ID=b2; rm "$D/wifi.armed"; attempt; calls 0 "no stamp"
BOOT_ID=b3; arm ""; attempt; calls 0 "empty stamp"
arm b1
BOOT_ID=""; attempt; calls 0 "unknown boot"
BOOT_ID=b4; ready=0; attempt; ready=1; attempt; calls 0 "boot never completed"
reason "Android did not finish starting in time."
BOOT_ID=b5; echo wifi=0 > "$S"; attempt; echo wifi=1 > "$S"; attempt; calls 0 "switched off"
[ ! -e "$D/wifi.reason" ] || fail "reason kept while switched off"
BOOT_ID=b6; touch "$D/wifi.pending"; attempt; calls 0 "paused"
reason "Paused: An earlier Wi-Fi start was not confirmed."
[ -f "$D/wifi.pending" ] || fail "pause marker removed"
rm "$D/wifi.pending"
BOOT_ID=b7; echo '300.01 1' > "$T/uptime"; attempt; calls 0 "late service start"
reason "Too long after boot to change the radio."
BOOT_ID=b8; rm "$T/uptime"; attempt; calls 0 "no clock"
echo '42.75 21.34' > "$T/uptime"

# One launch per boot. A check with no radio request saves the trace only.
: > "$D/wifi.stop" # Left by a service stop in an earlier boot: it must not cancel this check.
BOOT_ID=b9; attempt; attempt; calls 1 "armed in an earlier boot"
reason "Wi-Fi was already on."
[ ! -e "$D/wifi.run" ] || fail "check still shown as running"
[ "$(cat "$T/run_pid")" = "$!" ] || fail "check marker did not name the worker"
log '42.75 boot check'; log '42.75 client=3 ap=11'; log '42.75 already enabled'; log '42.75 runtime stack line'
log '42.75 saved hotspot setting: on'
[ -z "$(ls "$T/usb"/nDev-WiFi-*/ | grep -v '^wifi.log$')" ] || fail "logs saved without a radio request"
[ ! -e "$AP_MARK" ] || fail "hotspot marker left after a finished check"
# A restart in the same boot clears a dead check's marker and keeps a live one's.
echo 4242 > "$D/wifi.run"; attempt; calls 1 "same-boot restart"
[ ! -e "$D/wifi.run" ] || fail "stale check marker kept after a restart"
mkdir "$T/proc/4242"; echo 4242 > "$D/wifi.run"; attempt; calls 1 "restart during a check"
[ -e "$D/wifi.run" ] || fail "restart disowned a running check"
: > "$AP_MARK"; echo 0 > "$T/ap_on"
echo "Checking Wi-Fi startup." > "$D/wifi.reason"
wifi_settle; ap 0 "running check"
reason "Checking Wi-Fi startup."
[ -e "$D/wifi.run" ] && [ -e "$AP_MARK" ] || fail "settled under a running check"
# A check that was killed: its leftovers are cleared and the saved value put back.
rmdir "$T/proc/4242"
wifi_settle; ap 1 "killed check"
reason "The last Wi-Fi check was interrupted."
[ ! -e "$D/wifi.run" ] && [ ! -e "$AP_MARK" ] || fail "killed check left markers"
# A marker left by a power cut is from an earlier boot, even if its pid is in use again.
mkdir "$T/proc/4242"; echo 4242 > "$D/wifi.run"; : > "$D/wifi.pending"; : > "$AP_MARK"; echo 0 > "$T/ap_on"
echo "Checking Wi-Fi startup." > "$D/wifi.reason"
BOOT_ID=b9a; attempt; wifi_settle; calls 1 "boot after a power cut"
reason "Paused: An earlier Wi-Fi start was not confirmed."
ap 1 "boot after a power cut"
[ ! -e "$D/wifi.run" ] && [ -e "$D/wifi.pending" ] || fail "power cut: marker kept or pause lost"
rmdir "$T/proc/4242"; rm "$D/wifi.pending"
# A short check can end before the drive mounts. The trace waits for it.
fresh
BOOT_ID=b9b; usb=late; attempt; usb=yes
log '42.75 boot check'; log '42.75 already enabled'

# A stop that is not confirmed: system logs are saved, and the saved hotspot value is put back
# at once so the next boot starts the hotspot as stock does.
fresh
printf 'client=1 ap=13\nrequest projection AP off\nclient=1 ap=13\ntimed out\n' > "$T/script"
touch "$T/unconfirmed"
BOOT_ID=b10; attempt; calls 1 "stop"
reason "Paused: The radio did not finish switching in time."
# The next boot changes nothing and still says why.
BOOT_ID=b10a; attempt; calls 1 "boot after an unconfirmed stop"
reason "Paused: The radio did not finish switching in time."
rm "$T/unconfirmed" "$D/wifi.pending"
log '42.75 request projection AP off'; log '42.75 timed out'; log '42.75 saved hotspot setting: on'
for f in main.log system.log radio.log events.log kernel.log wifi-service.txt; do
    [ -s "$T/usb"/nDev-WiFi-*/"$f" ] || fail "missing $f"
done
grep -q 'logcat -d -b radio' "$T/usb"/nDev-WiFi-*/radio.log || fail "radio log is not a snapshot"
ap 1 "unconfirmed stop"
[ ! -e "$AP_MARK" ] || fail "marker kept after the value was put back"
# The same after a success, while the option stays on: no boot may depend on nDev for a radio.
fresh
printf 'request projection AP off\nrequest client on\nclient radio enabled\n' > "$T/script"
echo 0 > "$T/app/bin/address_after"
BOOT_ID=b11; attempt; calls 1 "stop and start"
reason "Wi-Fi was switched on and has an address."
ap 1 "success"
# A hotspot value that was already off is left off, and nothing is claimed.
fresh
echo 0 > "$T/ap_on"
BOOT_ID=b12; attempt; calls 1 "stop with the value already off"
ap 0 "value already off"; nolog 'saved hotspot setting'
[ ! -e "$AP_MARK" ] || fail "claimed a hotspot value that was already off"
# The same for a unit that never stored the value.
fresh
echo null > "$T/ap_on"
BOOT_ID=b12a; attempt; calls 1 "value never stored"
nolog 'saved hotspot setting'
[ ! -e "$AP_MARK" ] || fail "claimed a hotspot value that was never stored"
# Unreadable value: it could not be put back, so the radio is left alone.
fresh
rm "$T/ap_on"
BOOT_ID=b13; attempt; calls 0 "unreadable saved value"
reason "The saved hotspot setting could not be read."
log '42.75 saved hotspot setting unreadable'; log "42.75 hotspot read: Can't read key"
[ ! -e "$D/wifi.run" ] && [ ! -e "$AP_MARK" ] || fail "unreadable value left markers"
# The write back can fail: the marker stays and the service retries once per start.
fresh
echo 1 > "$T/ap_on"; touch "$T/put_fail"
BOOT_ID=b14; attempt; calls 1 "failed write back"
log '42.75 saved hotspot setting: not restored'; ap 0 "failed write back"
[ -e "$AP_MARK" ] || fail "marker lost after a failed write back"
wifi_settle; wifi_settle
rm "$T/settings_calls"; wifi_settle
[ ! -e "$T/settings_calls" ] || fail "retried the write back every second"
rm "$T/put_fail"; ap_tried=""
wifi_settle; ap 1 "retry"
[ ! -e "$AP_MARK" ] || fail "marker kept after the retry"
rm "$T/ap_on"; : > "$AP_MARK"
wifi_settle
[ -e "$AP_MARK" ] || fail "marker dropped while the value was unreadable"
: > "$T/ap_on"; ap_tried=""
wifi_settle
[ -e "$AP_MARK" ] || fail "marker dropped on an empty value"
rm "$AP_MARK"; ap_tried=""; echo 1 > "$T/ap_on"

# Success: the drive mounts only after the attempt. The whole trace still lands on it,
# with whether an address and ADB followed.
fresh
printf 'client=1 ap=11\nrequest client on\nclient=3 ap=11\nclient radio enabled\n' > "$T/script"
echo 2 > "$T/app/bin/address_after"
BOOT_ID=b15; usb=late; attempt; usb=yes; calls 1 "late drive"
log '42.75 boot check'; log '42.75 request client on'; log '42.75 client radio enabled'
log '42.75 client address: assigned'; log '42.75 ADB over Wi-Fi: on'
[ -s "$T/usb"/nDev-WiFi-*/kernel.log ] || fail "no system logs after a radio request"
fresh
echo 99 > "$T/app/bin/address_after"; adb=0
printf 'request client on\nclient radio enabled; could not clear pause\n' > "$T/script"
touch "$T/unconfirmed"
BOOT_ID=b16; attempt
log '42.75 client address: none after 20 s'; log '42.75 ADB over Wi-Fi: off'
reason "Paused: Wi-Fi was switched on, but the pause marker could not be removed."
rm "$T/unconfirmed" "$D/wifi.pending"
printf 'request client on\nclient radio enabled\n' > "$T/script"
BOOT_ID=b16a; attempt
reason "Wi-Fi was switched on but got no address within 20 seconds."
# The helper can die without a result.
printf 'client=1 ap=11\n' > "$T/script"
BOOT_ID=b16b; attempt
reason "The Wi-Fi check ended without a result."

# A unit whose date cannot format still gets a valid folder name, and never reuses a folder.
fresh
date() { echo "Mon Dec 28 16:00:00 2026"; }
printf 'client=3 ap=11\nalready enabled\n' > "$T/script"
BOOT_ID=b17-4f2a; attempt; BOOT_ID=b18-91c0; attempt
unset -f date
[ -s "$T/usb/nDev-WiFi-00000000-000000-b17/wifi.log" ] && [ -s "$T/usb/nDev-WiFi-00000000-000000-b18/wifi.log" ] ||
    fail "folder name fallback"
printf 'client=1 ap=11\nrequest client on\nclient=3 ap=11\nclient radio enabled\n' > "$T/script"

# No drive: nothing is saved anywhere, least of all on internal storage.
fresh
BOOT_ID=b19; usb=no; attempt; usb=yes; calls 1 "no drive"
[ -z "$(ls "$T/usb")" ] || fail "wrote to an unmounted drive path"
[ -z "$(find "$D" "$T/app" -name '*.log' -o -name '*.txt' -o -name 'nDev-WiFi-*')" ] || fail "trace on internal storage"

# Stopping the service asks a live check to stop and keeps its marker, so nothing settles or
# clears a pause beside it. A dead check's marker just goes. A pause stays either way.
mkdir "$T/proc/4242"; echo 4242 > "$D/wifi.run"; : > "$D/wifi.pending"
sh "$ROOT/svc/ndevd.sh" stop
[ -e "$D/wifi.stop" ] && [ -e "$D/wifi.run" ] && [ -e "$D/wifi.pending" ] || fail "service stop during a check"
rmdir "$T/proc/4242"; rm "$D/wifi.stop"
sh "$ROOT/svc/ndevd.sh" stop
[ ! -e "$D/wifi.stop" ] && [ ! -e "$D/wifi.run" ] && [ -e "$D/wifi.pending" ] || fail "service stop after a check"
rm "$D/wifi.pending"

# A failed write back at uninstall keeps the marker, so an update can still retry it.
: > "$AP_MARK"; echo 0 > "$T/ap_on"; touch "$T/put_fail"
: > "$D/wifi.pending"; : > "$D/wifi.stop"; echo 4242 > "$D/wifi.run"; rm -f "$T/beside_check"
echo old > "$D/wifi.reason"
restore_all
[ -e "$AP_MARK" ] || fail "uninstall dropped the marker after a failed write back"
[ ! -e "$D/wifi.pending" ] && [ ! -e "$D/wifi.done" ] || fail "uninstall left a pause or boot marker"
[ ! -e "$D/wifi.run" ] && [ ! -e "$D/wifi.stop" ] || fail "uninstall left a check or stop marker"
[ ! -e "$D/wifi.reason" ] || fail "uninstall left the last reason"
[ ! -e "$T/beside_check" ] || fail "uninstall put the value back before cancelling the check"
rm "$T/put_fail"
# Uninstall puts the saved hotspot value back and forgets the Wi-Fi choice.
: > "$AP_MARK"; echo 0 > "$T/ap_on"
restore_all
ap 1 "uninstall"
[ ! -e "$D/wifi.armed" ] && [ ! -e "$AP_MARK" ] || fail "uninstall left Wi-Fi state"
echo 'Wi-Fi decision, arming, boot gate, USB trace and restore checks passed'
