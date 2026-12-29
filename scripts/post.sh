#!/system/bin/sh
# First install / update: prepare nDev's state folder and default settings.
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
umask 022
mkdir -p "$D" || exit 1
chown 0:0 "$D"
chmod 755 "$D"
# Installing or updating is not a boot. Never act on a previous package's Wi-Fi setting.
# One file per call: an early toolbox rm -f stops at the first missing file.
for f in wifi.armed wifi.run wifi_owned settings.tmp stream.pids .status.lp .pkglist open.done; do
    rm -f "$D/$f"
done
cat "${NDEV_BOOT_FILE:-/proc/sys/kernel/random/boot_id}" > "$D/wifi.done" 2>/dev/null || :
if [ -s "$D/settings" ]; then
    {
        echo "wifi=0"
        while IFS= read -r line; do
            case "$line" in wifi=*) continue ;; esac
            echo "$line"
        done < "$D/settings"
    } > "$D/settings.tmp" && mv "$D/settings.tmp" "$D/settings" || exit 1
else
    {
        echo "wifi=0"
        echo "adb_usb=0"
        echo "adb_tcp=0"
        echo "open_on_boot=0"
        echo "logcat_big=0"
        echo "record_logs=0"
        echo "mute_shot=1"
        echo "stay_awake=0"
    } > "$D/settings" || exit 1
fi
rm -f "$D/wifi.pending"
chmod 644 "$D/settings"
[ -f "$D/stream.state" ] || echo "state=off" > "$D/stream.state"
chmod 644 "$D/stream.state"
exit 0
