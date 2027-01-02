#!/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Host check for the running ndevd.sh: auto-open, heartbeat and a reached recording limit.
# Uses a fake data dir, boot id, getprop and am.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
PID=""

cleanup() {
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
    fi
    rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

BIN=$TMP/bin
DATA=$TMP/data
mkdir -p "$BIN" "$DATA"
LOG=$TMP/am.log
BOOT=$TMP/boot_id
READY=$TMP/boot_ready
FAILED_ONCE=$TMP/failed_once
printf 'test-boot-1\n' > "$BOOT"
echo 0 > "$READY"

cat > "$BIN/getprop" <<EOF
#!/bin/sh
case "\$1" in
    sys.boot_completed) cat "$READY" ;;
    *) echo "" ;;
esac
EOF
cat > "$BIN/am" <<EOF
#!/bin/sh
echo "am \$*" >> "$LOG"
case "\${AM_MODE:-ok}" in
    error) echo "Error type 3"; exit 0 ;;
    fail) exit 1 ;;
    fail_once)
        if [ ! -e "$FAILED_ONCE" ]; then
            : > "$FAILED_ONCE"
            exit 1
        fi
        exit 0 ;;
esac
exit 0
EOF
chmod +x "$BIN/getprop" "$BIN/am"

write_settings() {
    {
        echo "wifi=0"
        echo "adb_usb=0"
        echo "adb_tcp=0"
        echo "open_on_boot=$1"
        echo "logcat_big=0"
        echo "record_logs=0"
    } > "$DATA/settings"
}

start_service() {
    NDEV_PATH="$BIN:$PATH" NDEV_DATA_DIR="$DATA" NDEV_AM="$BIN/am" \
        NDEV_GETPROP="$BIN/getprop" NDEV_BOOT_FILE="$BOOT" AM_MODE="${1:-ok}" \
        sh "$ROOT/svc/ndevd.sh" >/dev/null 2>&1 &
    PID=$!
}

stop_service() {
    if [ -n "$PID" ]; then
        kill "$PID" 2>/dev/null || true
        wait "$PID" 2>/dev/null || true
        PID=""
    fi
}

calls() {
    [ -f "$LOG" ] || { echo 0; return; }
    wc -l < "$LOG" | tr -d ' '
}

# First boot waits for sys.boot_completed, then launches once.
write_settings 1
start_service
sleep 1
[ "$(calls)" = 0 ] || { echo "launched before boot completed"; exit 1; }
echo 1 > "$READY"
sleep 3
case "$(cat "$DATA/service.alive" 2>/dev/null)" in
    "test-boot-1 "[0-9]*) ;;
    *) echo "the running service left no marker"; exit 1 ;;
esac
stop_service
[ "$(calls)" = 1 ] || { echo "expected 1 launch on first boot, got $(calls)"; exit 1; }
[ ! -e "$DATA/service.alive" ] || { echo "stopped service left its marker"; exit 1; }
[ "$(cat "$DATA/open.done" 2>/dev/null)" = test-boot-1 ] || {
    echo "open.done did not record boot id"; exit 1;
}

# A service restart in the same boot must not open it again.
start_service
sleep 1
stop_service
[ "$(calls)" = 1 ] || { echo "same-boot restart launched again"; exit 1; }

# A new boot opens it again.
printf 'test-boot-2\n' > "$BOOT"
start_service
sleep 2
stop_service
[ "$(calls)" = 2 ] || { echo "new boot did not launch, got $(calls)"; exit 1; }

# Disabled on a new boot must not launch and must mark that boot.
write_settings 0
printf 'test-boot-3\n' > "$BOOT"
start_service
sleep 1
stop_service
[ "$(calls)" = 2 ] || { echo "disabled setting launched, got $(calls)"; exit 1; }

# Turning it on mid-session and restarting the service in that same boot must not launch.
write_settings 1
start_service
sleep 1
stop_service
[ "$(calls)" = 2 ] || { echo "mid-session setting launched"; exit 1; }

# The next boot launches once.
printf 'test-boot-4\n' > "$BOOT"
start_service
sleep 2
stop_service
[ "$(calls)" = 3 ] || { echo "new boot after mid-session setting did not launch, got $(calls)"; exit 1; }

# am returning 0 with Error output is a failure and must not write the marker.
write_settings 1
printf 'test-boot-5\n' > "$BOOT"
rm -f "$DATA/open.done"
start_service error
sleep 2
stop_service
[ "$(calls)" = 4 ] || { echo "error-output launch count wrong, got $(calls)"; exit 1; }
[ ! -e "$DATA/open.done" ] || { echo "error-output launch wrote open.done"; exit 1; }

# A failed launch is retried and succeeds on the second attempt.
printf 'test-boot-6\n' > "$BOOT"
rm -f "$DATA/open.done" "$FAILED_ONCE"
start_service fail_once
sleep 7
stop_service
[ "$(calls)" = 6 ] || { echo "retry launch count wrong, got $(calls)"; exit 1; }
[ "$(cat "$DATA/open.done" 2>/dev/null)" = test-boot-6 ] || {
    echo "retry did not record boot id"; exit 1;
}

 # Missing settings (fresh install) is opt-in: no launch.
 rm -f "$DATA/settings" "$DATA/open.done"
 printf 'test-boot-7\n' > "$BOOT"
 start_service
 sleep 2
 stop_service
 [ "$(calls)" = 6 ] || { echo "missing settings launched, got $(calls)"; exit 1; }
 [ "$(cat "$DATA/open.done" 2>/dev/null)" = test-boot-7 ] || {
     echo "missing settings did not mark the boot"; exit 1;
 }

# A service restart keeps a reached recording limit; switching recording off clears it.
echo "state=capped" > "$DATA/stream.state"
echo "record_logs=1" > "$DATA/settings"
start_service
sleep 2
stop_service
[ "$(cat "$DATA/stream.state")" = state=capped ] || { echo "restart dropped the recording limit"; exit 1; }
echo "record_logs=0" > "$DATA/settings"
start_service
sleep 2
stop_service
[ "$(cat "$DATA/stream.state")" = state=off ] || { echo "recording limit kept after switching off"; exit 1; }

 echo "auto-open checks passed"
