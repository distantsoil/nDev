#!/bin/sh
# Host checks for service fixes: df parsing and stay-awake marker handling.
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
SETTINGS_PREV=$TMP/prev
mkdir -p "$BIN" "$DATA"
: > "$CALL_LOG"
: > "$DF_OUT"
: > "$SETTINGS_PREV"
export CALL_LOG DF_OUT SETTINGS_PREV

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
chmod +x "$BIN/df" "$BIN/settings" "$BIN/svc" "$BIN/chown"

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
    NDEV_DATA_DIR="$DATA" NDEV_PATH="$BIN:$PATH" NDEV_DF="$BIN/df" \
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
run_ndev restore_all
[ ! -e "$DATA/stay_prev" ] || fail "restore_all left stay marker"
assert_log_has "settings put global stay_on_while_plugged_in 4"

# post.sh writes stay_awake=0 and keeps an existing stay marker.
POST_DATA=$TMP/postdata
mkdir -p "$POST_DATA"
printf '2\n' > "$POST_DATA/stay_prev"
NDEV_DATA_DIR="$POST_DATA" PATH="$BIN:$PATH" sh "$ROOT/scripts/post.sh" || fail "post.sh failed"
[ "$(cat "$POST_DATA/stay_prev" 2>/dev/null)" = 2 ] || fail "post.sh removed stay marker"
found=0
found_mute=0
while IFS='=' read -r k v; do
    if [ "$k" = "stay_awake" ] && [ "$v" = "0" ]; then
        found=1
    fi
    if [ "$k" = "mute_shot" ] && [ "$v" = "1" ]; then
        found_mute=1
    fi
done < "$POST_DATA/settings"
[ "$found" = 1 ] || fail "post.sh default settings missing stay_awake=0"
[ "$found_mute" = 1 ] || fail "post.sh default settings missing mute_shot=1"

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
