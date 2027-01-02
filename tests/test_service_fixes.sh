#!/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Host checks for the service: df and ls parsing, settings defaults, stay-awake marker handling,
# the recorder and its limits, and what install, update and uninstall keep.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

BIN=$TMP/bin
DATA=$TMP/data
FUNCS=$TMP/ndevd.funcs
STATUS_FUNCS=$TMP/status.funcs
CALL_LOG=$TMP/calls.log
DF_OUT=$TMP/df.out
LS_OUT=$TMP/ls.out
SETTINGS_PREV=$TMP/prev
mkdir -p "$BIN" "$DATA"
: > "$CALL_LOG"
: > "$DF_OUT"
: > "$SETTINGS_PREV"
export CALL_LOG DF_OUT LS_OUT SETTINGS_PREV

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

cat > "$BIN/df" <<'EOF'
#!/bin/sh
if [ "$1" = "-k" ]; then
    echo "-k: No such file or directory" >&2
    exit 1
fi
cat "$DF_OUT"
EOF
cat > "$BIN/fakels" <<'EOF'
#!/bin/sh
cat "$LS_OUT"
EOF
cat > "$BIN/settings" <<'EOF'
#!/bin/sh
echo "settings $*" >> "$CALL_LOG"
case "$1" in
    get) cat "$SETTINGS_PREV" 2>/dev/null ;;
esac
exit 0
EOF
cat > "$BIN/svc" <<'EOF'
#!/bin/sh
echo "svc $*" >> "$CALL_LOG"
exit 0
EOF
cat > "$BIN/chown" <<'EOF'
#!/bin/sh
exit 0
EOF
chmod +x "$BIN/df" "$BIN/fakels" "$BIN/settings" "$BIN/svc" "$BIN/chown"

# Copy only the function/header part of each script, up to its main dispatch line.
extract_functions() {
    src=$1
    marker=$2
    out=$3
    : > "$out"
    while IFS= read -r line; do
        case "$line" in
            "$marker") break ;;
        esac
        printf '%s\n' "$line" >> "$out"
    done < "$src"
}

extract_functions "$ROOT/svc/ndevd.sh" 'case "$1" in' "$FUNCS"
extract_functions "$ROOT/bin/ndev-status.sh" 'if [ "$1" = "--usb" ]; then' "$STATUS_FUNCS"

run_ndev() {
    NDEV_DATA_DIR="$DATA" NDEV_PATH="$BIN:$PATH" NDEV_DF="$BIN/df" NDEV_LS="$BIN/fakels" \
        NDEV_SETTINGS="$BIN/settings" NDEV_SVC="$BIN/svc" NDEV_BOOT_FILE=/dev/null \
        sh -c '. "$1"; shift; "$@"' sh "$FUNCS" "$@"
}

run_status() {
    NDEV_DATA_DIR="$DATA" NDEV_PATH="$BIN:$PATH" NDEV_DF="$BIN/df" \
        sh -c '. "$1"; shift; "$@"' sh "$STATUS_FUNCS" "$@"
}

expect_number_between() {
    name=$1
    val=$2
    min=$3
    max=$4
    case "$val" in
        ''|*[!0-9]*) fail "$name is not numeric: '$val'" ;;
    esac
    if [ "$val" -lt "$min" ] || [ "$val" -gt "$max" ]; then
        fail "$name out of range: $val not in $min..$max"
    fi
}

assert_log_has() {
    found=0
    while IFS= read -r line; do
        case "$line" in
            "$1") found=1 ;;
        esac
    done < "$CALL_LOG"
    [ "$found" = 1 ] || fail "missing expected call: $1"
}

# free_kb must not use df -k and must parse suffixed and plain numeric values.
cat > "$DF_OUT" <<'EOF'
Filesystem      Size   Used  Free
/dev/fuse       3.0G   2.3G  653.2M
EOF
kb=$(run_ndev free_kb /data)
expect_number_between "free_kb 653.2M" "$kb" 660000 680000

cat > "$DF_OUT" <<'EOF'
Filesystem      Size   Used  Free
/dev/fuse       3.0G   1.8G  1.2G
EOF
kb=$(run_ndev free_kb /data)
expect_number_between "free_kb 1.2G" "$kb" 1200000 1300000

cat > "$DF_OUT" <<'EOF'
Filesystem 1K-blocks Used Available Use% Mounted on
/dev/fuse 5000000 1000 1234567 1% /data
EOF
kb=$(run_ndev free_kb /data)
[ "$kb" = 1234567 ] || fail "free_kb plain numeric: got '$kb'"

# Huge G values must not overflow 32-bit arithmetic and look like low space.
cat > "$DF_OUT" <<'EOF'
Filesystem      Size   Used  Free
/dev/fuse       8192G  4096G  4096G
EOF
kb=$(run_ndev free_kb /data)
expect_number_between "free_kb 4096G" "$kb" 2000000000 2147483647
if run_ndev is_low_space /data; then
    fail "low-space guard flagged 4096G"
fi

# Low-space guard compares the parsed KB against MIN_FREE_KB (262144).
cat > "$DF_OUT" <<'EOF'
Filesystem      Size   Used  Free
/dev/fuse       1.0G   0.9G  102.4M
EOF
kb=$(run_ndev free_kb /data)
expect_number_between "free_kb 102.4M" "$kb" 100000 110000
if ! run_ndev is_low_space /data; then
    fail "low-space guard missed 102.4M"
fi
cat > "$DF_OUT" <<'EOF'
Filesystem      Size   Used  Free
/dev/fuse       3.0G   2.3G  653.2M
EOF
if run_ndev is_low_space /data; then
    fail "low-space guard flagged 653.2M"
fi

# Status Storage uses the same parser.
mb=$(run_status free_of /data)
case "$mb" in
    *' MB') ;;
    *) fail "free_of format: '$mb'" ;;
esac
expect_number_between "free_of 653.2M" "${mb% MB}" 640 660

# Folder size: the unit's ls has no link count, leaves out a folder's size, and a log can pass 2 GB.
cat > "$LS_OUT" <<'EOF'
drwxr-xr-x root     root              2027-01-01 10:00 sub
-rw-r--r-- root     sdcard_rw     1025 2027-01-01 10:00 00-README.txt
-rwxrwx--- root     sdcard_rw 3221225472 2027-01-01 10:00 main.log
EOF
kb=$(run_ndev size_kb /rec)
[ "$kb" = 3145731 ] || fail "size_kb with the unit's ls: got '$kb'"
cat > "$LS_OUT" <<'EOF'
total 4
drwxr-xr-x 1 user 197609    0 Jan  1 18:10 sub
-rw-r--r-- 1 user 197609 2048 Jan  1 18:10 main.log
EOF
kb=$(run_ndev size_kb /rec)
[ "$kb" = 2 ] || fail "size_kb with a link count: got '$kb'"
: > "$LS_OUT"
kb=$(run_ndev size_kb /rec)
[ "$kb" = 0 ] || fail "size_kb of a missing folder: got '$kb'"

# Settings: defaults for missing keys, raw values for the recording limits.
rm -f "$DATA/settings"
for pair in mute_shot=0 ccnc_style=1 wifi=0 record_cap_mb=0; do
    [ "$(run_ndev setting "${pair%%=*}")" = "${pair#*=}" ] || fail "default is not $pair"
done
printf 'ccnc_style=0\nmute_shot=1\nrecord_cap_mb=1024\n' > "$DATA/settings"
[ "$(run_ndev setting ccnc_style)$(run_ndev setting mute_shot)" = 01 ] || fail "saved switches not read"
[ "$(run_ndev setting_value record_cap_mb)" = 1024 ] || fail "recording limit lost its value"
[ "$(run_ndev setting_value record_cap_min)" = 0 ] || fail "missing limit has no default"

# Starting again makes the service marker readable again.
# Some filesystems ignore chmod (Git Bash on Windows), so only assert modes where they work.
: > "$DATA/.mode_probe"
chmod 600 "$DATA/.mode_probe" 2>/dev/null || true
case "$(ls -l "$DATA/.mode_probe")" in
    -rw-------*) modes=1 ;;
    *) modes=0 ;;
esac
rm -f "$DATA/.mode_probe"
run_ndev mark_alive
chmod 600 "$DATA/service.alive" 2>/dev/null || true
run_ndev mark_alive
if [ "$modes" = 1 ]; then
    case "$(ls -l "$DATA/service.alive")" in
        -rw-r--r--*) ;;
        *) fail "service marker is not readable by the app" ;;
    esac
fi

# The recorder, one pass at a time, with stand-ins for the drive and the capture processes.
cat > "$TMP/record.test" <<'EOF'
. "$1"
fail() { echo "FAIL: recorder: $*" >&2; exit 1; }
echo 1 > "$SB"
stop_stream
[ ! -e "$SB" ] || fail "stop kept the start time"
usb_root() { [ -z "$usb" ] || echo "$usb"; }
is_low_space() { [ "$low" = 1 ]; }
stream_alive() { [ -e "$D/live" ]; }
stop_stream() { rm -f "$D/live" "$SB"; }
start_stream() { mkdir -p "$1/rec"; echo "$1/rec" > "$SD"; uptime_s > "$SB"; : > "$D/live"; starts=$((starts + 1)); }
size_kb() { [ "$1" = "$usb/rec" ] || fail "measured '$1'"; echo "$kb"; }
watch_streams() { [ "$1" = "$usb/rec" ] || fail "watched '$1'"; [ "$down" = 0 ]; }
clock() { echo "$1.50 7.00" > "$NDEV_UPTIME"; }
step() { # record_logs, expected state, what
    record_step "$1"
    [ "$(cat "$ST")" = "state=$2" ] || fail "$3: $(cat "$ST") instead of $2"
}
usb=$D/usb; low=0; kb=100; starts=0; down=0; clock 1000

echo record_cap_mb=256 > "$S"
step 1 recording "start"
kb=262143; step 1 recording "just under the size limit"
down=1; step 1 partial "one log down"
down=0; step 1 recording "log back"
kb=262144; step 1 capped "size limit"
[ ! -e "$D/live" ] && [ -e "$SD" ] || fail "limit did not stop the capture or lost the folder"
echo record_cap_mb=0 > "$S"; step 1 capped "limit removed without switching off"
usb=""; step 1 capped "drive unplugged at the limit"
usb=$D/usb; step 1 capped "drive back at the limit"
[ "$starts" = 1 ] || fail "restarted at the limit"
step 0 off "switched off"
[ ! -e "$SD" ] || fail "switched off but kept the folder"
step 1 recording "switched on again"
[ "$starts" = 2 ] || fail "did not start again"

echo record_cap_min=15 > "$S"
clock 1899; step 1 recording "just under the time limit"
clock 1900; step 1 capped "time limit"
step 0 off "switched off after the time limit"
step 1 recording "new recording"
rm "$SB"; clock 99999; step 1 recording "unknown start time"
printf 'record_cap_mb=5\nrecord_cap_min=abc\n' > "$S"
kb=99999999; step 1 recording "limits that are not offered"
echo record_cap_mb=256 > "$S"
low=1; step 1 low_space "free-space floor"
low=0; kb=1; step 1 recording "space again"
for gone in "$SD" "$usb/rec"; do
    n=$starts
    rm -r "$gone"; step 1 waiting "$gone is gone"
    [ ! -e "$D/live" ] || fail "logs go on without $gone"
    step 1 recording "new recording after $gone"
    [ "$starts" = $((n + 1)) ] || fail "no new recording after $gone"
done
usb=""; step 1 waiting "drive unplugged"
EOF
rm -rf "$DATA"
mkdir -p "$DATA"
NDEV_DATA_DIR="$DATA" NDEV_PATH="$PATH" NDEV_BOOT_FILE=/dev/null NDEV_UPTIME="$TMP/uptime" \
    sh "$TMP/record.test" "$FUNCS" || fail "recorder checks"

# A log that ends while others go on is noted and started again, with real processes.
cat > "$BIN/logcat" <<'EOF'
#!/bin/sh
echo "$2 line"
[ ! -e "$BROKEN.$2" ] || exit 1
exec sleep 60
EOF
echo 'echo snapshot' > "$BIN/dmesg"
chmod +x "$BIN/logcat" "$BIN/dmesg"
mkfifo "$TMP/kmsg"
cat > "$TMP/watch.test" <<'EOF'
. "$1"
REC=$2
fail() { echo "FAIL: log watch: $*" >&2; exit 1; }
size_kb() { case "$1" in "$big") echo 1000000 ;; *) echo 1 ;; esac; }
all() { echo "$main_pid $sys_pid $radio_pid $events_pid $crash_pid $kmsg_pid"; }
end() { kill "$1"; wait "$1" 2>/dev/null; }
trap 'kill $main_pid $sys_pid $radio_pid $events_pid $kmsg_pid $holder 2>/dev/null' EXIT
sleep 60 > "$NDEV_KMSG" & holder=$! # Keeps the stand-in kernel stream open.
big=none
crash_pid=-
cat() { command cat "$@"; } # Like the unit's shell, which has its own cat.
for s in main system radio events kernel; do start_log "$REC" "$s"; done
save_pids
sleep 1
case "$(tr '\0' ' ' < "/proc/$kmsg_pid/cmdline")" in
    "cat "*|*"/cat "*) ;;
    *) fail "the kernel stream is not cat, so stop would leave it running" ;;
esac
before=$(all)
watch_streams "$REC" || fail "all running but reported down"
[ "$(all)" = "$before" ] && [ ! -s "$REC/09-errors.log" ] || fail "touched running logs"

end "$main_pid"
watch_streams "$REC" || fail "first restart reported down"
[ -d "/proc/$main_pid" ] && [ "$(all)" != "$before" ] || fail "main not started again"
case "$(cat "$SP")" in *" $(all)") ;; *) fail "new PID not saved, so stop would miss it" ;; esac
case "$(cat "$REC/09-errors.log")" in *"again: main") ;; *) fail "restart not noted" ;; esac

end "$radio_pid"
if watch_streams "$REC"; then fail "radio down but reported fine before the retry"; fi
: > "$BROKEN.radio"
retry_in=1; watch_streams "$REC" || fail "retry reported down"
sleep 1
if watch_streams "$REC"; then fail "radio keeps ending but reported fine"; fi
rm "$BROKEN.radio"
retry_in=1; watch_streams "$REC"; sleep 1
watch_streams "$REC" || fail "radio back but reported down"

end "$kmsg_pid"
watch_streams "$REC" || fail "kernel stream counts as a lost log"
retry_in=1; watch_streams "$REC"
[ "$(grep -c snapshot "$REC/kernel.log")" = 2 ] && [ -d "/proc/$kmsg_pid" ] || fail "no new kernel snapshot and stream"

big=$REC/main.log
end "$main_pid"; retry_in=0; watch_streams "$REC"; sleep 1
[ -s "$REC/main-2.log" ] || fail "full file was used again"
EOF
rm -rf "$DATA"
mkdir -p "$DATA" "$TMP/watch"
BROKEN="$TMP/broken" NDEV_DATA_DIR="$DATA" NDEV_PATH="$PATH" NDEV_BOOT_FILE=/dev/null NDEV_LOGCAT="$BIN/logcat" \
    NDEV_DMESG="$BIN/dmesg" NDEV_KMSG="$TMP/kmsg" NDEV_CAT="$(command -v cat)" sh "$TMP/watch.test" "$FUNCS" "$TMP/watch" || fail "log watch checks"

# stay_awake: capture prior value once, restore it on disable.
rm -rf "$DATA"
mkdir -p "$DATA"
printf '2\n' > "$SETTINGS_PREV"
: > "$CALL_LOG"

run_ndev apply_stay_awake 1
[ "$(cat "$DATA/stay_prev" 2>/dev/null)" = 2 ] || fail "stay marker did not capture 2"
assert_log_has "settings get global stay_on_while_plugged_in"
assert_log_has "svc power stayon true"

printf '7\n' > "$SETTINGS_PREV"
run_ndev apply_stay_awake 1
[ "$(cat "$DATA/stay_prev" 2>/dev/null)" = 2 ] || fail "stay marker was overwritten"

: > "$CALL_LOG"
run_ndev apply_stay_awake 0
[ ! -e "$DATA/stay_prev" ] || fail "stay marker left behind on disable"
assert_log_has "settings put global stay_on_while_plugged_in 2"

# Empty marker (no saved value) falls back to svc power stayon false.
: > "$CALL_LOG"
: > "$DATA/stay_prev"
run_ndev apply_stay_awake 0
[ ! -e "$DATA/stay_prev" ] || fail "empty stay marker left behind"
assert_log_has "svc power stayon false"

# Missing marker is safe and makes no changes.
: > "$CALL_LOG"
rm -f "$DATA/stay_prev"
run_ndev apply_stay_awake 0
[ ! -e "$DATA/stay_prev" ] || fail "disable created a stay marker"
[ ! -s "$CALL_LOG" ] || fail "disable with missing marker made calls"

# restore_all restores the saved value and removes the marker.
: > "$CALL_LOG"
printf '4\n' > "$DATA/stay_prev"
for f in service.alive stream.start wifi.reason last_shot .log.77; do echo x > "$DATA/$f"; done
run_ndev restore_all
for f in stay_prev service.alive stream.start wifi.reason last_shot .log.77; do
    [ ! -e "$DATA/$f" ] || fail "restore_all left $f"
done
assert_log_has "settings put global stay_on_while_plugged_in 4"

# post.sh writes the default settings and keeps an existing stay marker.
POST_DATA=$TMP/postdata
mkdir -p "$POST_DATA"
printf '2\n' > "$POST_DATA/stay_prev"
NDEV_DATA_DIR="$POST_DATA" PATH="$BIN:$PATH" sh "$ROOT/scripts/post.sh" || fail "post.sh failed"
[ "$(cat "$POST_DATA/stay_prev" 2>/dev/null)" = 2 ] || fail "post.sh removed stay marker"
[ "$(cat "$POST_DATA/settings")" = "wifi=0
adb_usb=0
adb_tcp=0
open_on_boot=0
logcat_big=0
record_logs=0
stay_awake=0
mute_shot=0
ccnc_style=1
welcome_seen=0
record_cap_mb=0
record_cap_min=0" ] || fail "post.sh default settings: $(cat "$POST_DATA/settings")"
# An update keeps what was saved, also in a last line without an end, and adds the new keys.
printf 'adb_usb=1\nwifi=1\nmute_shot=1\nccnc_style=0\nrecord_cap_mb=1024\nrecord_logs=1' > "$POST_DATA/settings"
echo x > "$POST_DATA/wifi.reason"
NDEV_DATA_DIR="$POST_DATA" PATH="$BIN:$PATH" sh "$ROOT/scripts/post.sh" || fail "post.sh failed on update"
[ "$(cat "$POST_DATA/settings")" = "wifi=0
adb_usb=1
mute_shot=1
ccnc_style=0
record_cap_mb=1024
record_logs=1
adb_tcp=0
open_on_boot=0
logcat_big=0
stay_awake=0
welcome_seen=0
record_cap_min=0" ] || fail "post.sh updated settings: $(cat "$POST_DATA/settings")"
[ ! -e "$POST_DATA/wifi.reason" ] || fail "update kept the last Wi-Fi reason"
# 1.0.0 switched the screenshot on by itself, and it never worked: off after the update.
printf 'wifi=0\nadb_usb=0\nadb_tcp=1\nopen_on_boot=0\nlogcat_big=0\nrecord_logs=0\nmute_shot=1\nstay_awake=0\n' > "$POST_DATA/settings"
NDEV_DATA_DIR="$POST_DATA" PATH="$BIN:$PATH" sh "$ROOT/scripts/post.sh" || fail "post.sh failed on update from 1.0.0"
grep -qx mute_shot=0 "$POST_DATA/settings" && ! grep -q mute_shot=1 "$POST_DATA/settings" && grep -qx adb_tcp=1 "$POST_DATA/settings" ||
    fail "update from 1.0.0: $(cat "$POST_DATA/settings")"

# preun.sh: an update (incoming version staged) keeps settings and owned markers but disarms
# Wi-Fi; an uninstall clears everything.
UN_DATA=$TMP/undata
mkdir -p "$UN_DATA" "$TMP/stage"
run_preun() {
    (cd "$ROOT" && NDEV_DATA_DIR="$UN_DATA" NDEV_PATH="$BIN:$PATH" NDEV_SETTINGS="$BIN/settings" \
        NDEV_SVC="$BIN/svc" NDEV_BOOT_FILE=/dev/null NDEV_STAGE="$1" sh scripts/preun.sh) || fail "preun.sh failed"
}
echo adb_tcp=1 > "$UN_DATA/settings"
: > "$UN_DATA/adb_tcp_owned"; : > "$UN_DATA/wifi.armed"; printf '2\n' > "$UN_DATA/stay_prev"
: > "$CALL_LOG"
run_preun "$TMP/stage"
[ -s "$UN_DATA/settings" ] && [ -e "$UN_DATA/adb_tcp_owned" ] || fail "update dropped settings or the ADB marker"
[ -e "$UN_DATA/stay_prev" ] && [ ! -s "$CALL_LOG" ] || fail "update reverted keep-awake"
[ ! -e "$UN_DATA/wifi.armed" ] || fail "update kept the Wi-Fi arming stamp"
run_preun "$TMP/nostage"
[ ! -e "$UN_DATA/settings" ] && [ ! -e "$UN_DATA/adb_tcp_owned" ] || fail "uninstall left settings or the ADB marker"
assert_log_has "settings put global stay_on_while_plugged_in 2"

echo "service fixes checks passed"
