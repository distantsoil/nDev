#!/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Host check for ndevd.sh KEY_MUTE long-press screenshot watcher.
# Uses a fake getevent that plays recorded lines, a fake uptime and a fake app tools script.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

BIN=$TMP/bin
APP=$TMP/app
DATA=$TMP/data
FUNCS=$TMP/ndevd.funcs
UPTIME=$TMP/uptime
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

# Like the real one: with -c 1 it prints one event and exits, and the last word is padded.
# Each line of $EVENTS is "<uptime> <event line>".
cat > "$BIN/getevent" <<'EOF'
#!/bin/sh
if [ "$1" = -pl ]; then
    cat "$DEVICES"
    exit 0
fi
[ "$1 $2 $3 $4" = "-l -c 1 /dev/input/event2" ] || exit 1
n=$(cat "$EVENTS.n" 2>/dev/null || echo 0)
n=$((n + 1))
echo "$n" > "$EVENTS.n"
i=0
while read -r at line; do
    i=$((i + 1))
    if [ "$i" = "$n" ]; then
        echo "$at.00 1.00" > "$NDEV_UPTIME"
        echo "$line                "
        exit 0
    fi
done < "$EVENTS"
: > "$EVENTS.done"
exit 1
EOF
cat > "$APP/bin/ndev-tools.sh" <<'EOF'
#!/bin/sh
echo "$*" >> "$SHOTS"
EOF
chmod +x "$BIN/getevent" "$APP/bin/ndev-tools.sh"

# The layout getevent -pl prints on an EV6, shortened.
DEVICES=$TMP/devices
cat > "$DEVICES" <<'EOF'
add device 1: /dev/input/event4
  name:     "fts_ts"
  events:
    KEY (0001): BTN_TOOL_FINGER       BTN_TOUCH             KEY_KP1               KEY_KEYBOARD
add device 2: /dev/input/event2
  name:     "daudio_wp_daudioplus_cvev_us_can"
  events:
    KEY (0001): KEY_J                 KEY_K                 KEY_L                 KEY_SEMICOLON
                KEY_MUTE              KEY_VOLUMEDOWN        KEY_VOLUMEUP          KEY_POWER
add device 3: /dev/input/event3
  name:     "knob"
EOF

play() { # Runs the watcher on event2 until every event is played.
    rm -f "$EVENTS.n" "$EVENTS.done"
    : > "$SHOTS"
    EVENTS="$EVENTS" DEVICES="$DEVICES" SHOTS="$SHOTS" NDEV_UPTIME="$UPTIME" \
    NDEV_PATH="$BIN:$PATH" NDEV_DATA_DIR="$DATA" NDEV_APP_DIR="$APP" \
    NDEV_GETEVENT="$BIN/getevent" NDEV_SHOT_HOLD=2 NDEV_BOOT_FILE=/dev/null \
        sh -c '. "$1"; hotkey_devices > "$2"; hotkey_device /dev/input/event2' sh "$FUNCS" "$TMP/found" &
    watcher=$!
    tries=0
    while [ ! -e "$EVENTS.done" ] && [ "$tries" -lt 60 ]; do
        sleep 1
        tries=$((tries + 1))
    done
    kill "$watcher" 2>/dev/null || true
    wait "$watcher" 2>/dev/null || true
    [ -e "$EVENTS.done" ] || fail "the watcher stopped before the last event"
    got=$(wc -l < "$SHOTS" | tr -d ' ')
}

# A 2 s hold, a short press, a 3 s hold, and keys that must not count.
cat > "$EVENTS" <<'EOF'
100 EV_KEY       KEY_K                DOWN
100 EV_SYN       SYN_REPORT           00000000
102 EV_KEY       KEY_K                UP
103 EV_KEY       KEY_MUTE             DOWN
104 EV_KEY       KEY_MUTE             UP
105 EV_KEY       KEY_MUTE             DOWN
108 EV_KEY       KEY_MUTE             UP
110 EV_KEY       KEY_VOLUMEUP         DOWN
115 EV_KEY       KEY_VOLUMEUP         UP
120 EV_KEY       KEY_MUTE             UP
EOF
printf 'mute_shot=1\n' > "$DATA/settings"
play
[ "$(cat "$TMP/found")" = /dev/input/event2 ] || fail "wrong devices: $(cat "$TMP/found")"
[ "$got" = 2 ] || fail "expected 2 screenshots from the two long presses, got $got"
while IFS= read -r line; do
    [ "$line" = "screenshot" ] || fail "unexpected tools call: $line"
done < "$SHOTS"

# An UP that was missed must not turn the next short press into a long one.
cat > "$EVENTS" <<'EOF'
200 EV_KEY       KEY_K                DOWN
260 EV_KEY       KEY_K                DOWN
261 EV_KEY       KEY_K                UP
EOF
play
[ "$got" = 0 ] || fail "a missed release made a short press count"

# Switched off, or never chosen: no screenshot, even on a long press.
cat > "$EVENTS" <<'EOF'
300 EV_KEY       KEY_K                DOWN
305 EV_KEY       KEY_K                UP
EOF
for saved in mute_shot=0 stay_awake=0; do
    echo "$saved" > "$DATA/settings"
    play
    [ "$got" = 0 ] || fail "expected no screenshots with only $saved saved, got $got"
done
echo "hotkey checks passed"
