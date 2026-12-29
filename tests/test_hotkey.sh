#!/bin/sh
# Host check for ndevd.sh KEY_MUTE long-press screenshot watcher.
# Uses a scripted fake getevent, a fake clock and a fake app tools script.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

BIN=$TMP/bin
APP=$TMP/app
DATA=$TMP/data
FUNCS=$TMP/ndevd.funcs
CLOCK=$TMP/clock
CLOCK_IDX=$TMP/clock.idx
DATE_FN=$TMP/date.fn
EVENTS=$TMP/events
SHOTS=$TMP/shots.log
mkdir -p "$BIN" "$APP/bin" "$DATA"
: > "$SHOTS"

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

# Copy only the function/header part of ndevd.sh, up to its main dispatch line.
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

cat > "$BIN/getevent" <<'EOF'
#!/bin/sh
cat "$EVENTS_FILE"
EOF
# Shell function, not a PATH executable, so the test works where PATH cannot hold a C:/ path.
cat > "$DATE_FN" <<'EOF'
date() {
    i=0
    if [ -f "$CLOCK_IDX" ]; then
        i=$(cat "$CLOCK_IDX")
    fi
    i=$((i + 1))
    echo "$i" > "$CLOCK_IDX"
    j=0
    val=0
    while IFS= read -r line; do
        j=$((j + 1))
        if [ "$j" = "$i" ]; then
            val=$line
            break
        fi
    done < "$CLOCK"
    echo "$val"
}
EOF
cat > "$APP/bin/ndev-tools.sh" <<'EOF'
#!/bin/sh
echo "$*" >> "$SHOTS"
EOF
chmod +x "$BIN/getevent" "$APP/bin/ndev-tools.sh"

printf 'mute_shot=1\n' > "$DATA/settings"

# Scripted seconds for each DOWN/UP edge: long (100->102), short (103->104), repeat long (105->107).
cat > "$CLOCK" <<'EOF'
100
102
103
104
105
107
EOF
cat > "$EVENTS" <<'EOF'
/dev/input/event2: EV_KEY       KEY_K                DOWN
/dev/input/event2: EV_KEY       KEY_K                UP
/dev/input/event2: EV_KEY       KEY_MUTE             DOWN
/dev/input/event2: EV_KEY       KEY_MUTE             UP
/dev/input/event2: EV_KEY       KEY_MUTE             DOWN
/dev/input/event2: EV_KEY       KEY_MUTE             REPEAT
/dev/input/event2: EV_KEY       KEY_MUTE             REPEAT
/dev/input/event2: EV_KEY       KEY_MUTE             UP
/dev/input/event2: EV_SYN       SYN_REPORT           00000000
/dev/input/event2: EV_KEY       KEY_VOLUMEUP         DOWN
/dev/input/event2: EV_KEY       KEY_VOLUMEUP         UP
/dev/input/event2: EV_KEY       KEY_MUTE             UP
EOF

EVENTS_FILE="$EVENTS" CLOCK="$CLOCK" CLOCK_IDX="$CLOCK_IDX" SHOTS="$SHOTS" \
NDEV_PATH="$BIN:$PATH" NDEV_DATA_DIR="$DATA" NDEV_APP_DIR="$APP" \
NDEV_GETEVENT="$BIN/getevent" NDEV_SHOT_HOLD=2 NDEV_BOOT_FILE=/dev/null \
sh -c '. "$1"; . "$2"; "$GETEVENT" -l | hotkey_filter' sh "$FUNCS" "$DATE_FN"

got=$(wc -l < "$SHOTS" | tr -d ' ')
[ "$got" = 2 ] || fail "expected 2 screenshots (long press and repeat long press), got $got"
while IFS= read -r line; do
    [ "$line" = "screenshot" ] || fail "unexpected tools call: $line"
done < "$SHOTS"

# Disabled hotkey: mute_shot=0 yields no screenshot, even on a long press.
printf 'mute_shot=0\n' > "$DATA/settings"
rm -f "$CLOCK_IDX"
: > "$SHOTS"
EVENTS_FILE="$EVENTS" CLOCK="$CLOCK" CLOCK_IDX="$CLOCK_IDX" SHOTS="$SHOTS" \
NDEV_PATH="$BIN:$PATH" NDEV_DATA_DIR="$DATA" NDEV_APP_DIR="$APP" \
NDEV_GETEVENT="$BIN/getevent" NDEV_SHOT_HOLD=2 NDEV_BOOT_FILE=/dev/null \
sh -c '. "$1"; . "$2"; "$GETEVENT" -l | hotkey_filter' sh "$FUNCS" "$DATE_FN"
got=$(wc -l < "$SHOTS" | tr -d ' ')
[ "$got" = 0 ] || fail "expected no screenshots when mute_shot=0, got $got"
echo "hotkey checks passed"
