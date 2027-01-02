#!/system/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# First install / update: prepare nDev's state folder and default settings.
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
umask 022
mkdir -p "$D" || exit 1
chown 0:0 "$D"
chmod 755 "$D"
# Files that versions before 1.1.0 left writable by every app.
for f in "$D"/*; do [ ! -f "$f" ] || chmod 644 "$f"; done
# Installing or updating is not a boot. Never act on a previous package's Wi-Fi setting.
# One file per call: an early toolbox rm -f stops at the first missing file.
for f in wifi.armed wifi.run wifi.reason wifi_owned settings.tmp stream.pids stream.start service.alive \
    .status.lp .pkglist open.done; do
    rm -f "$D/$f"
done
cat "${NDEV_BOOT_FILE:-/proc/sys/kernel/random/boot_id}" > "$D/wifi.done" 2>/dev/null || :
# 1.0.0 saved mute_shot=1 for everyone, but it never worked. Nobody chose it, so it starts off.
skip=mute_shot
if [ -s "$D/settings" ]; then
    while IFS= read -r line || [ -n "$line" ]; do
        case "$line" in ccnc_style=*) skip="" ;; esac # Written by 1.1.0 or later.
    done < "$D/settings"
fi
# Other saved values stay; keys this version added get their defaults. The app's order: Ndev.KEYS.
{
    echo "wifi=0" || exit 1
    seen=" wifi "
    if [ -s "$D/settings" ]; then
        while IFS= read -r line || [ -n "$line" ]; do
            key=${line%%=*}
            case "$seen" in *" $key "*) continue ;; esac
            [ "$key" != "$skip" ] || continue
            echo "$line" || exit 1
            seen="$seen$key "
        done < "$D/settings"
    fi
    for line in adb_usb=0 adb_tcp=0 open_on_boot=0 logcat_big=0 record_logs=0 stay_awake=0 \
        mute_shot=0 ccnc_style=1 welcome_seen=0 record_cap_mb=0 record_cap_min=0; do
        case "$seen" in *" ${line%%=*} "*) continue ;; esac
        echo "$line" || exit 1
    done
} > "$D/settings.tmp" && mv "$D/settings.tmp" "$D/settings" || exit 1
rm -f "$D/wifi.pending"
chmod 644 "$D/settings"
[ -f "$D/stream.state" ] || echo "state=off" > "$D/stream.state"
chmod 644 "$D/stream.state"
exit 0
