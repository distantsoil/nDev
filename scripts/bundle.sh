#!/system/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# One-shot diagnostic bundle on the USB drive. Run as root:
#   sh /data/nemesis/apps/ndev/scripts/bundle.sh
# The folder contains device identifiers; review before sharing.
PATH=${NDEV_PATH:-/data/nemesis/bin:/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin${PATH:+:$PATH}}
export PATH

N=${NDEV_NEMESIS:-/system/xbin/nemesis}
PROC_MOUNTS=${NDEV_PROC_MOUNTS:-/proc/mounts}
SCREENCAP=${NDEV_SCREENCAP:-/system/bin/screencap}
NR=${NDEV_NEMESIS_DIR:-/data/nemesis}
ND=${NDEV_DATA_DIR:-/data/nemesis/ndev}

case "$0" in
    */*) APP_DIR=$(cd "${0%/*}/.." 2>/dev/null && pwd) ;;
    *) APP_DIR=/data/nemesis/apps/ndev ;;
esac
[ -n "$APP_DIR" ] || APP_DIR=/data/nemesis/apps/ndev
TOOLS="$APP_DIR/bin/ndev-tools.sh"

usb_root() {
    [ -r "$PROC_MOUNTS" ] || return 1
    while read -r dev mnt rest; do
        case "$dev" in
            /dev/block/*) ;;
            *) continue ;;
        esac
        [ -n "$mnt" ] || continue
        if [ "$PROC_MOUNTS" != /proc/mounts ]; then
            echo "$mnt"
            return 0
        fi
        case "$mnt" in
            /storage/usb[0-9]*|/mnt/media_rw/usb*|/storage/udisk[0-9]*|/mnt/udisk[0-9]*)
                echo "$mnt"
                return 0
                ;;
        esac
    done < "$PROC_MOUNTS"
    return 1
}

ROOT=$(usb_root) || {
    echo "No USB drive connected."
    exit 1
}

STAMP=$(date +%Y%m%d-%H%M%S 2>/dev/null)
case "$STAMP" in
    ""|*[!0-9-]*) STAMP=$(date +%s 2>/dev/null) ;;
esac
case "$STAMP" in
    ""|*[!0-9-]*) STAMP=00000000-000000 ;;
esac

D="$ROOT/NEMESIS-diag-$STAMP"
n=1
until mkdir "$D" 2>/dev/null; do
    D="$ROOT/NEMESIS-diag-$STAMP-$n"
    n=$((n + 1))
    if [ "$n" -gt 500 ]; then
        echo "Cannot create a folder on the USB drive."
        exit 1
    fi
done

exec 2>>"$D/09-errors.log"

{
    echo "nDev diagnostic bundle"
    echo "======================"
    echo "started: $(date)"
    echo "WARNING: this folder contains device identifiers (serials, Wi-Fi/Bluetooth"
    echo "names and addresses, locations, logs). Review it before sharing."
    echo
    echo "01-identity.txt     getprop (identifiers)"
    echo "02-state.txt        NEMESIS version, health, packages, services, LivePatch, ADB, storage"
    echo "03-services.txt     services with mode, state and PID"
    echo "04-storage.txt      cache, NEMESIS and package storage"
    echo "05-network.txt      Wi-Fi, wlan0 IPv4, ADB and USB drive"
    echo "06-queue.txt        NEMESIS job queue"
    echo "07-ndev.txt         nDev live state, Wi-Fi startup markers and last screenshot result"
    echo "08-wifi-trace.txt   end of the last Wi-Fi startup trace, when it is on this drive"
    echo "09-errors.log       messages from the commands below and above, often empty"
    echo "10-update.txt       last NEMESIS update result and its backup"
    echo "11-log-files.txt    names and sizes of the files in /data/nemesis/logs"
    echo "12-usb-session.txt  end of the USB session log"
    echo "20-nemesis-log.txt  NEMESIS log"
    echo "21-logcat.txt       main logcat snapshot"
    echo "22-events.txt       events buffer snapshot"
    echo "23-dmesg.txt        kernel ring buffer"
    echo "24-screen.png       screen snapshot, when screencap is available"
    echo "logs/               copy of /data/nemesis/logs, when present"
} > "$D/00-README.txt"

echo "nDev diagnostic bundle started $(date)" > "$D/00-started.txt"
echo "run as: $(id)" >> "$D/00-started.txt"

{
    echo "=== getprop ==="
    getprop
} > "$D/01-identity.txt" 2>&1

{
    echo "=== version ==="
    "$N" version 2>&1
    echo
    echo "=== health ==="
    "$N" health 2>&1
    echo
    echo "=== packages ==="
    "$N" pkg-list 2>&1
    echo
    echo "=== services ==="
    "$N" service list 2>&1
    echo
    echo "=== LivePatch ==="
    "$N" livepatch status 2>&1
    echo
    echo "=== ADB ==="
    "$N" adb status 2>&1
    echo
    echo "=== storage ==="
    "$N" storage 2>&1
    echo
    echo "=== nDev settings ==="
    cat "$ND/settings" 2>&1
    echo
    echo "=== nDev stream ==="
    cat "$ND/stream.state" 2>&1
    cat "$ND/stream.dir" 2>&1
} > "$D/02-state.txt" 2>&1

if [ -f "$TOOLS" ]; then
    sh "$TOOLS" services > "$D/03-services.txt" 2>>"$D/09-errors.log"
    sh "$TOOLS" storage > "$D/04-storage.txt" 2>>"$D/09-errors.log"
    sh "$TOOLS" network > "$D/05-network.txt" 2>>"$D/09-errors.log"
    {
        echo "=== state ==="
        sh "$TOOLS" state
        for f in wifi.armed wifi.pending wifi.done wifi.stop wifi.reason last_shot; do
            echo
            echo "=== $f ==="
            if [ ! -e "$ND/$f" ]; then
                echo "(not there)"
            elif [ -s "$ND/$f" ]; then
                cat "$ND/$f"
            else
                echo "(there, empty)"
            fi
        done
    } > "$D/07-ndev.txt" 2>>"$D/09-errors.log"
    {
        for f in "$ROOT"/nDev-WiFi-*; do
            [ ! -d "$f" ] || last=$f
        done
        echo "Folder: ${last:-none on this drive}"
        echo
        sh "$TOOLS" logs-read wifi 200
    } > "$D/08-wifi-trace.txt" 2>>"$D/09-errors.log"
    sh "$TOOLS" logs-read usb-session 300 > "$D/12-usb-session.txt" 2>>"$D/09-errors.log"
else
    echo "Missing $TOOLS" > "$D/03-services.txt"
    echo "Missing $TOOLS" > "$D/04-storage.txt"
    echo "Missing $TOOLS" > "$D/05-network.txt"
fi
{
    echo "=== last result ==="
    if [ -f "$NR/update/last-result" ]; then cat "$NR/update/last-result"; else echo "No update recorded."; fi
    echo
    echo "=== backup ==="
    if [ -d "$NR/update/backup" ]; then
        cat "$NR/update/backup/version"
        ls -l "$NR/update/backup/"
    else
        echo "No backup."
    fi
} > "$D/10-update.txt" 2>&1
{
    for f in "$NR/logs" "$NR/logs"/*; do
        [ -d "$f" ] || continue
        echo "=== $f ==="
        ls -l "$f/"
        echo
    done
} > "$D/11-log-files.txt" 2>&1
"$N" queue list > "$D/06-queue.txt" 2>&1

"$N" log dump > "$D/20-nemesis-log.txt" 2>&1
logcat -d -v threadtime > "$D/21-logcat.txt" 2>&1
logcat -b events -d -v time > "$D/22-events.txt" 2>&1
dmesg > "$D/23-dmesg.txt" 2>&1
if [ -x "$SCREENCAP" ]; then
    if "$SCREENCAP" -p > "$D/24-screen.png" 2>>"$D/09-errors.log" && [ -s "$D/24-screen.png" ]; then
        :
    else
        rm -f "$D/24-screen.png"
    fi
fi
if [ -d "$NR/logs" ]; then
    cp -r "$NR/logs" "$D/logs" 2>>"$D/09-errors.log"
fi

sync
echo "saved=$D"
exit 0
