#!/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Host check for bin/ndev-tools.sh, bin/ndev-status.sh and scripts/bundle.sh using fake NEMESIS
# and Android tools.
set -eu
ROOT=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT INT TERM

BIN=$TMP/bin
USB=$TMP/usb
USB_FAIL=$TMP/usb_fail
USB_EMPTY=$TMP/usb_empty
PROC=$TMP/proc_mounts
PROC_FAIL=$TMP/proc_fail
PROC_EMPTY=$TMP/proc_empty
NOPROC=$TMP/no_mounts
mkdir -p "$BIN" "$USB" "$USB_FAIL" "$USB_EMPTY" "$TMP/data"

echo "/dev/block/sda1 $USB vfat rw 0 0" > "$PROC"
echo "/dev/block/sda2 $USB_FAIL vfat rw 0 0" > "$PROC_FAIL"
echo "/dev/block/sda3 $USB_EMPTY vfat rw 0 0" > "$PROC_EMPTY"
echo "rootfs / rootfs ro 0 0" > "$NOPROC"

cat > "$BIN/nemesis" <<'EOF'
#!/bin/sh
case "$1" in
    service)
        [ "${SERVICES_EMPTY:-0}" = 1 ] && exit 0
        echo "ndev/ndevd|restart|running|4242"
        echo "other/svc|once|stopped|0"
        ;;
    storage)
        [ "${STORAGE_EMPTY:-0}" = 1 ] && exit 0
        echo "cache|2097152|0"
        echo "nemesis|3145728|4096"
        echo "package|com.example.app|1536|0"
        echo "package|com.example.big|3000000000|0"
        ;;
    adb)
        echo "usb=on"
        echo "tcp=on"
        echo "ip=192.168.4.20"
        echo "port=5555"
        ;;
    version) echo "1.19.0" ;;
    health)
        echo "safe=2"
        echo "last=other|Other App"
        echo "service=other/svc"
        ;;
    pkg-list)
        echo "ndev|nDev|0|application,service|2.0.0|Tools||0"
        echo "other|Other App|0|service|1.0||/x.png|1"
        ;;
    livepatch)
        echo "wrapper=1 safe=0"
        echo "/system/app/One.apk mounted"
        echo "/system/lib/two.so farmed"
        ;;
esac
exit 0
EOF

cat > "$BIN/df" <<'EOF'
#!/bin/sh
[ "${DF_FAIL:-0}" = 1 ] && exit 1
case "$1" in
    /data)
        echo "Filesystem      Size  Used Avail Use% Mounted on"
        echo "/dev/block/dm-0  991.9M 352.1M 639.8M 36% /data"
        ;;
    /data/nemesis/storage)
        [ "${DF_FALLBACK:-0}" = 1 ] && exit 1
        echo "Filesystem      Size  Used Avail Use% Mounted on"
        echo "/dev/block/sda1  2.9G 612.8M 2.3G 21% /data/nemesis/storage"
        ;;
    /oem_data)
        echo "Filesystem      Size  Used Avail Use% Mounted on"
        echo "/dev/block/sda1  2.9G 612.8M 2.3G 21% /oem_data"
        ;;
    *)
        echo "Filesystem               Size     Used     Free   Blksize"
        echo "$1                       7.5G     1.0G     ${USB_FREE:-6.5G}   4096"
        ;;
esac
exit 0
EOF

cat > "$BIN/dumpsys" <<'EOF'
#!/bin/sh
[ "$1" = wifi ] || exit 1
echo "Wi-Fi is ${WIFI_STATE:-enabled}"
echo "Wi-Fi AP is disabled"
EOF

cat > "$BIN/ip" <<'EOF'
#!/bin/sh
[ "${IP_FAIL:-0}" = 1 ] && exit 1
echo "2: wlan0: <BROADCAST,MULTICAST,UP,LOWER_UP> mtu 1500"
echo "    inet 192.168.4.20/24 brd 192.168.4.255 scope global wlan0"
EOF

cat > "$BIN/ifconfig" <<'EOF'
#!/bin/sh
echo "wlan0: ip 192.168.4.21 mask 255.255.255.0 flags [up]"
echo "          ether 00:11:22:33:44:55  txqueuelen 1000  (Ethernet)"
EOF

cat > "$BIN/screencap" <<'EOF'
#!/bin/sh
if [ "${SCREENCAP_FAIL:-0}" = 1 ]; then
    echo "screencap: permission denied" >&2
    echo "second line" >&2
    exit 1
fi
if [ "${SCREENCAP_EMPTY:-0}" = 1 ]; then
    exit 0
fi
echo "PNGDATA"
EOF
cat > "$BIN/getprop" <<'EOF'
#!/bin/sh
case "$1" in
    persist.sys.usb.config) echo "${USB_CONFIG:-}" ;;
    service.adb.tcp.port) echo "${TCP_PORT:-}" ;;
esac
EOF

cat > "$BIN/settings" <<'EOF'
#!/bin/sh
case "$*" in
    "get global wifi_on") echo 0 ;;
    "get global wifi_ap_on") echo 1 ;;
    *) echo "unexpected settings call: $*" >&2; exit 1 ;;
esac
EOF

cat > "$BIN/iptables" <<'EOF'
#!/bin/sh
[ "$*" = -S ] || exit 1
echo "-P INPUT ACCEPT"
echo "-N bw_INPUT"
echo "-N NEM_WPP"
echo "-A INPUT -j NEM_WPP"
EOF

# The unit's ls for the folders whose modes matter; a host cannot always set those modes.
cat > "$BIN/ls" <<'EOF'
#!/bin/sh
case "$2" in
    */nem/)
        echo "drwxrwxrwx root     root              2027-01-01 10:00 autolock"
        echo "drwxr-xr-x root     root              2027-01-01 10:00 settings"
        echo "lrwxrwxrwx root     root              2027-01-01 10:00 logs -> storage/logs"
        echo "-rw-rw-rw- root     root        65536 2027-01-01 10:00 nemesis.log"
        ;;
    */nem/settings/)
        echo "-rw-r--r-- root     root           40 2027-01-01 10:00 garage"
        echo "-rw------- root     root           40 2027-01-01 10:00 private"
        ;;
    */NEMESIS-logs-*)
        echo "-rwxrwx--- root     sdcard_rw 300000000 2027-01-01 10:00 main.log"
        ;;
esac
EOF
for f in "$BIN"/*; do chmod +x "$f"; done

export NDEV_NEMESIS="$BIN/nemesis"
export NDEV_DATA_DIR="$TMP/data"
export NDEV_PROC_MOUNTS="$PROC"
export NDEV_DUMPSYS="$BIN/dumpsys"
export NDEV_IP="$BIN/ip"
export NDEV_IFCONFIG="$BIN/ifconfig"
export NDEV_SCREENCAP="$BIN/screencap"
export NDEV_DF="$BIN/df"
export NDEV_GETPROP="$BIN/getprop"
export NDEV_BOOT_FILE="$TMP/boot"
export NDEV_NEMESIS_DIR="$TMP/nem"
export NDEV_HMGAPI_DIR="$TMP/hmg"
echo bootB > "$TMP/boot"

fail() {
    echo "$*" >&2
    exit 1
}

contains() {
    case "$1" in
        *"$2"*) return 0 ;;
    esac
    return 1
}

out=$(sh "$ROOT/bin/ndev-tools.sh" services) || fail "services failed"
contains "$out" "#Services" || fail "services missing #Services"
contains "$out" "ndev/ndevd|running, restart, PID 4242" || fail "services row wrong: $out"
contains "$out" "other/svc|stopped, once, PID 0" || fail "stopped service row wrong: $out"

out=$(SERVICES_EMPTY=1 sh "$ROOT/bin/ndev-tools.sh" services) || fail "empty services failed"
[ "$out" = "#Services" ] || fail "empty services output wrong: $out"

out=$(sh "$ROOT/bin/ndev-tools.sh" storage) || fail "storage failed"
contains "$out" "#Storage" || fail "storage missing #Storage"
contains "$out" "Summary|964.9 MB used of 3.9 GB|360550|1015705|627507|3040870" || fail "storage summary wrong: $out"
contains "$out" "Cache|2 MB / 0 KB|2097152|0" || fail "cache row wrong: $out"
contains "$out" "NEMESIS|3 MB / 4 KB|3145728|4096" || fail "nemesis row wrong: $out"
contains "$out" "Package com.example.app|1.5 KB / 0 KB|1536|0" || fail "package row wrong: $out"
contains "$out" "Package com.example.big|2862 MB / 0 KB|3000000000|0" || fail "large package row wrong: $out"
case "$out" in
    "#Storage"*"Summary|964.9 MB used of 3.9 GB|360550|1015705|627507|3040870"*"Cache|2 MB / 0 KB|2097152|0"*) ;;
    *) fail "storage summary/rows order wrong: $out" ;;
esac

out=$(DF_FALLBACK=1 sh "$ROOT/bin/ndev-tools.sh" storage) || fail "storage fallback failed"
contains "$out" "Summary|964.9 MB used of 3.9 GB|360550|1015705|627507|3040870" || fail "storage fallback summary wrong: $out"

expected="#Storage
Summary|964.9 MB used of 3.9 GB|360550|1015705|627507|3040870"
out=$(STORAGE_EMPTY=1 sh "$ROOT/bin/ndev-tools.sh" storage) || fail "empty storage failed"
[ "$out" = "$expected" ] || fail "empty storage output wrong: $out"

out=$(DF_FAIL=1 sh "$ROOT/bin/ndev-tools.sh" storage) || fail "missing df storage failed"
contains "$out" "Summary|0 KB used of 0 KB|0|0|0|0" || fail "missing df summary wrong: $out"
contains "$out" "Cache|2 MB / 0 KB|2097152|0" || fail "missing df lost rows: $out"

out=$(sh "$ROOT/bin/ndev-tools.sh" network) || fail "network failed"
contains "$out" "#Network" || fail "network missing #Network"
contains "$out" "Wi-Fi|on" || fail "wifi row wrong: $out"
contains "$out" "Wi-Fi IPv4|192.168.4.20" || fail "wlan0 ip row wrong: $out"
contains "$out" "ADB over USB|on" || fail "ADB USB row wrong: $out"
contains "$out" "ADB over Wi-Fi|on" || fail "ADB TCP row wrong: $out"
contains "$out" "ADB IP|192.168.4.20" || fail "ADB IP row wrong: $out"
contains "$out" "ADB port|5555" || fail "ADB port row wrong: $out"
contains "$out" "USB drive|Connected" || fail "USB row wrong: $out"

out=$(IP_FAIL=1 sh "$ROOT/bin/ndev-tools.sh" network) || fail "ifconfig fallback failed"
contains "$out" "Wi-Fi IPv4|192.168.4.21" || fail "ifconfig fallback IP wrong: $out"
if contains "$out" "00:11:22:33:44:55"; then
    fail "network output leaked a MAC address"
fi

for state in disabled enabling disabling "unknown state"; do
    out=$(WIFI_STATE="$state" sh "$ROOT/bin/ndev-tools.sh" network) || fail "network failed"
    case "$state" in disabled) expect=off ;; *) expect=${state%% *} ;; esac
    contains "$out" "Wi-Fi|$expect" || fail "wrong client state: $out"
    contains "$out" "Wi-Fi IPv4|none" || fail "hotspot address shown as client: $out"
done

out=$(NDEV_PROC_MOUNTS="$NOPROC" sh "$ROOT/bin/ndev-tools.sh" network) || fail "no-USB network failed"
contains "$out" "USB drive|Not connected" || fail "no-USB row wrong: $out"

out=$(sh "$ROOT/bin/ndev-tools.sh" screenshot) || fail "screenshot failed: $out"
saved=${out#saved=}
[ "$out" != "$saved" ] || fail "screenshot output missing saved=: $out"
[ -f "$saved" ] || fail "screenshot file missing: $saved"
[ -s "$saved" ] || fail "screenshot file empty: $saved"
[ "$(cat "$saved")" = PNGDATA ] || fail "screenshot content wrong"
case "$saved" in
    "$USB"/ndev-screenshot-????????-??????.png) ;;
    *) fail "screenshot filename wrong: $saved" ;;
esac
[ "$(cat "$TMP/data/last_shot")" = "ok $saved" ] || fail "last screenshot not recorded"
out=$(sh "$ROOT/bin/ndev-tools.sh" state) || fail "state failed"
contains "$out" "LastShot|Saved ndev-screenshot-" || fail "last screenshot not in state: $out"

rc=0
out=$(NDEV_PROC_MOUNTS="$NOPROC" sh "$ROOT/bin/ndev-tools.sh" screenshot 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "screenshot without USB succeeded"
[ "$out" = "No USB drive connected." ] || fail "no-USB screenshot reason wrong: $out"
[ "$(cat "$TMP/data/last_shot")" = "err No USB drive connected." ] || fail "failed screenshot not recorded"

rc=0
out=$(NDEV_PROC_MOUNTS="$PROC_FAIL" SCREENCAP_FAIL=1 sh "$ROOT/bin/ndev-tools.sh" screenshot 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "failed screencap succeeded"
[ "$out" = "screencap: permission denied" ] || fail "screencap failure reason wrong: $out"
for f in "$USB_FAIL"/ndev-screenshot-*.png; do
    if [ -e "$f" ]; then
        fail "failed screencap left a file: $f"
    fi
done

rc=0
out=$(NDEV_PROC_MOUNTS="$PROC_EMPTY" SCREENCAP_EMPTY=1 sh "$ROOT/bin/ndev-tools.sh" screenshot 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "empty screencap succeeded"
[ "$out" = "Screenshot is empty." ] || fail "empty screencap reason wrong: $out"

# state: every line is there when there is nothing to report.
out=$(NDEV_DATA_DIR="$TMP/nodata" NDEV_PROC_MOUNTS="$NOPROC" sh "$ROOT/bin/ndev-tools.sh" state) || fail "empty state failed"
[ "$out" = "Service|stopped
Usb|disconnected
Recording|off
RecordDir|
RecordSize|
UsbFree|
Wifi|off
WifiReason|
AdbUsb|unknown
AdbTcp|off
AdbUsbOwned|0
AdbTcpOwned|0
StayAwake|off
LastShot|" ] || fail "empty state wrong: $out"

LIVE=$TMP/live
REC=$USB/NEMESIS-logs-20270101-100000
mkdir -p "$LIVE" "$REC"
awk 'BEGIN { for (i = 0; i < 2048; i++) printf "x" }' > "$REC/main.log"
echo state=recording > "$LIVE/stream.state"
echo "$REC" > "$LIVE/stream.dir"
printf 'adb_usb=1\nwifi=1\n' > "$LIVE/settings"
echo bootA > "$LIVE/wifi.armed"
echo "Wi-Fi was already on|really." > "$LIVE/wifi.reason"
echo "err screencap: permission denied" > "$LIVE/last_shot"
: > "$LIVE/adb_usb_owned"
: > "$LIVE/stay_prev"
live_state() {
    NDEV_DATA_DIR="$LIVE" USB_CONFIG=mtp,adb TCP_PORT=5555 sh "$ROOT/bin/ndev-tools.sh" state
}
mkdir -p "$TMP/proc/4242"
export NDEV_PROC="$TMP/proc"
echo "bootB 4242" > "$LIVE/service.alive"
out=$(live_state) || fail "state failed"
[ "$out" = "Service|running
Usb|connected
Recording|recording
RecordDir|$REC
RecordSize|2 KB
UsbFree|6.5 GB
Wifi|armed
WifiReason|Wi-Fi was already on/really.
AdbUsb|on
AdbTcp|on
AdbUsbOwned|1
AdbTcpOwned|0
StayAwake|on
LastShot|Failed: screencap: permission denied" ] || fail "live state wrong: $out"

for old in "bootB 4243" "bootA 4242" "bootB " ""; do # Gone, from an earlier boot, cut short.
    echo "$old" > "$LIVE/service.alive"
    contains "$(live_state)" "Service|stopped" || fail "counts as running: '$old'"
done
for st in waiting partial low_space capped; do
    echo "state=$st" > "$LIVE/stream.state"
    contains "$(live_state)" "Recording|$st" || fail "recording state $st not shown"
done
: > "$LIVE/wifi.run"
contains "$(live_state)" "Wifi|checking" || fail "running check not shown"
: > "$LIVE/wifi.pending"
contains "$(live_state)" "Wifi|paused" || fail "pause does not win over a check"
rm "$LIVE/wifi.run" "$LIVE/wifi.pending"
echo bootB > "$LIVE/wifi.armed"
contains "$(live_state)" "Wifi|armed
WifiReason|Waiting for the next restart." || fail "switched on in this boot: $(live_state)"
echo wifi=0 > "$LIVE/settings"
contains "$(live_state)" "Wifi|off
WifiReason|
" || fail "old reason shown while off: $(live_state)"

# Logs: list, bounded read and copy.
NEM=$TMP/nem
WIFI_OLD=$USB/nDev-WiFi-20261231-100000-b0
WIFI_NEW=$USB/nDev-WiFi-20270101-100000-b1
mkdir -p "$NEM/logs/ndev" "$NEM/logs/other" "$TMP/hmg/logs/light" "$WIFI_OLD" "$WIFI_NEW"
logs() { NDEV_DATA_DIR="$LIVE" sh "$ROOT/bin/ndev-tools.sh" "$@"; }

for id in recorder wifi ndev packages; do
    out=$(NDEV_DATA_DIR="$TMP/data" NDEV_PROC_MOUNTS="$NOPROC" sh "$ROOT/bin/ndev-tools.sh" logs-read "$id") ||
        fail "missing $id log is an error"
    case "$out" in
        "No "*.) ;;
        *) fail "missing $id log: '$out'" ;;
    esac
done
out=$(NDEV_DATA_DIR="$TMP/data" NDEV_PROC_MOUNTS="$NOPROC" sh "$ROOT/bin/ndev-tools.sh" logs-list) || fail "empty logs-list failed"
[ "$out" = "recorder|Recorded logs|Not available
wifi|Wi-Fi startup trace|Not available
ndev|nDev and NEMESIS|Not available
packages|Package logs|Not available" ] || fail "empty logs-list wrong: $out"

echo old > "$WIFI_OLD/wifi.log"
awk 'BEGIN { for (i = 1; i <= 9000; i++) print "entry " i " C:\\new" }' > "$WIFI_NEW/wifi.log"
echo "service line" > "$NEM/logs/ndev/ndevd.log"
echo "nemesis line" > "$NEM/nemesis.log"
echo "package line" > "$NEM/logs/other/svc.log"
echo "session line" > "$NEM/logs/usb-session.log"
echo "mod line" > "$TMP/hmg/logs/light/mod.log"

out=$(logs logs-list) || fail "logs-list failed"
contains "$out" "recorder|Recorded logs|NEMESIS-logs-20270101-100000, 2 KB" || fail "recorder row wrong: $out"
contains "$out" "wifi|Wi-Fi startup trace|nDev-WiFi-20270101-100000-b1, " || fail "wifi row wrong: $out"
contains "$out" "ndev|nDev and NEMESIS|Files: 2, 2 KB" || fail "ndev row wrong: $out"
contains "$out" "packages|Package logs|Files: 3, 3 KB" || fail "packages row wrong: $out"

logs logs-read wifi > "$TMP/out" || fail "logs-read failed"
[ "$(wc -l < "$TMP/out")" -eq 200 ] || fail "default is not 200 lines: $(wc -l < "$TMP/out")"
[ "$(sed -n 1p "$TMP/out")" = 'entry 8801 C:\new' ] && [ "$(sed -n '$p' "$TMP/out")" = 'entry 9000 C:\new' ] ||
    fail "not the end of the newest trace, or changed text"
logs logs-read wifi 99999 > "$TMP/out"
[ "$(wc -l < "$TMP/out")" -eq 500 ] || fail "limit is not 500 lines"
logs logs-read wifi 'x;y' > "$TMP/out"
[ "$(wc -l < "$TMP/out")" -eq 200 ] || fail "bad line count not replaced by the default"
# Long lines: at most 64 KB, and no half line at the top.
awk 'BEGIN { for (i = 1; i <= 900; i++) printf "begin %0300d end\n", i }' > "$WIFI_NEW/wifi.log"
logs logs-read wifi 500 > "$TMP/out"
[ "$(wc -c < "$TMP/out")" -le 65536 ] && [ "$(wc -c < "$TMP/out")" -gt 60000 ] || fail "64 KB limit: $(wc -c < "$TMP/out")"
! grep -qv '^begin .* end$' "$TMP/out" || fail "cut line shown"
printf 'only line, no end' > "$WIFI_NEW/wifi.log"
[ "$(logs logs-read wifi)" = 'only line, no end' ] || fail "unfinished line lost"

out=$(logs logs-read ndev) || fail "ndev read failed"
contains "$out" "== logs/ndev/ndevd.log ==
service line" || fail "service log missing: $out"
contains "$out" "== nemesis.log ==
nemesis line" || fail "NEMESIS log missing: $out"
out=$(logs logs-read packages 10)
[ "$(echo "$out" | wc -l)" -le 10 ] || fail "several files pass the line limit: $out"
out=$(logs logs-read packages)
contains "$out" "package line" && contains "$out" "session line" && contains "$out" "mod line" || fail "package logs missing: $out"
if contains "$out" "service line"; then fail "nDev's log listed as a package log"; fi
# Many big logs, in paths with spaces: the newest eight, within 64 KB and the lines asked for.
MANY="$TMP/nem many"
mkdir -p "$MANY/logs/ndev"
many() { (export NDEV_NEMESIS_DIR="$MANY"; logs logs-read ndev "$@"); }
awk 'BEGIN { for (i = 1; i <= 100; i++) printf "begin %0300d end\n", i }' > "$MANY/nemesis.log"
for i in 01 02 03 04 05 06 07 08 09 10 11 12; do
    cp "$MANY/nemesis.log" "$MANY/logs/ndev/ndevd $i.log"
    touch -t "2026010112$i" "$MANY/logs/ndev/ndevd $i.log"
done
many 500 > "$TMP/out" || fail "reading many logs failed"
[ "$(wc -c < "$TMP/out")" -le 65536 ] && [ "$(wc -c < "$TMP/out")" -gt 40000 ] || fail "many logs: $(wc -c < "$TMP/out") bytes"
[ "$(grep -c '^== ' "$TMP/out")" -eq 8 ] || fail "not eight logs: $(grep '^== ' "$TMP/out")"
grep -qx '== nemesis.log ==' "$TMP/out" && grep -qx '== logs/ndev/ndevd 12.log ==' "$TMP/out" &&
    grep -qx '== logs/ndev/ndevd 06.log ==' "$TMP/out" || fail "not the newest logs: $(grep '^== ' "$TMP/out")"
! grep -v '^== .* ==$' "$TMP/out" | grep -v '^$' | grep -qv '^begin .* end$' || fail "many logs: cut line shown"
for n in 1 3 4 7 25 200 500; do
    many "$n" > "$TMP/out" || fail "reading $n lines of many logs failed"
    [ "$(wc -l < "$TMP/out")" -le "$n" ] && grep -q '^begin .* end$' "$TMP/out" ||
        fail "asked for $n lines, got $(wc -l < "$TMP/out")"
done
# A name that is also a pattern is read as itself.
GLOB="$TMP/nem glob"
mkdir -p "$GLOB/logs/ndev"
echo "plain line" > "$GLOB/logs/ndev/app1.log"
echo "bracket line" > "$GLOB/logs/ndev/app[1].log"
out=$(export NDEV_NEMESIS_DIR="$GLOB"; logs logs-read ndev)
contains "$out" "plain line" && contains "$out" "bracket line" || fail "pattern in a log name: $out"
[ -z "$(ls -A "$LIVE" | grep '^\.log')" ] || fail "logs-read left its work file"
rc=0
logs logs-read ../settings >/dev/null 2>&1 || rc=$?
[ "$rc" -eq 2 ] || fail "unknown log id accepted"

rc=0
out=$(NDEV_PROC_MOUNTS="$NOPROC" logs logs-copy 2>&1) || rc=$?
[ "$rc" -eq 1 ] && [ "$out" = "No USB drive connected." ] || fail "copy without USB: $rc $out"
rc=0
out=$(USB_FREE=10.0M logs logs-copy 2>&1) || rc=$?
[ "$rc" -eq 1 ] && contains "$out" "Not enough space on the USB drive: 10 MB free" || fail "copy to a full drive: $rc $out"
for f in "$USB"/nDev-logs-*; do [ ! -e "$f" ] || fail "full drive left $f"; done

out=$(logs logs-copy) || fail "logs-copy failed: $out"
copy=${out#saved=}
case "$copy" in "$USB"/nDev-logs-????????-??????) ;; *) fail "copy folder wrong: $out" ;; esac
cmp "$REC/main.log" "$copy/recorder/main.log" || fail "recorded log not copied"
cmp "$WIFI_NEW/wifi.log" "$copy/wifi/wifi.log" || fail "Wi-Fi trace not copied"
cmp "$NEM/logs/ndev/ndevd.log" "$copy/ndev/ndevd.log" || fail "service log not copied"
cmp "$NEM/nemesis.log" "$copy/ndev/nemesis.log" || fail "NEMESIS log not copied"
cmp "$NEM/logs/other/svc.log" "$copy/packages/other/svc.log" || fail "package log not copied"
cmp "$NEM/logs/usb-session.log" "$copy/packages/usb-session.log" || fail "session log not copied"
cmp "$TMP/hmg/logs/light/mod.log" "$copy/hmgapi/light/mod.log" || fail "HMG-API log not copied"
grep -q 'NOT redacted' "$copy/README.txt" || fail "copy lacks the privacy warning"
# A big recording stays where it is, on the same drive, and the note says so.
out=$(NDEV_LS="$BIN/ls" logs logs-copy) || fail "logs-copy with a big recording failed: $out"
copy=${out#saved=}
[ ! -e "$copy/recorder" ] && grep -q 'NEMESIS-logs-20270101-100000' "$copy/README.txt" || fail "big recording copied or not named"

# Status: details from NEMESIS, permissions, mods and platform, without any setting's value.
mkdir -p "$NEM/update/backup" "$NEM/settings" "$NEM/epp/switches" "$NEM/apps" "$TMP/procfs/4242" "$TMP/procfs/77" \
    "$TMP/net/wlan0" "$TMP/net/lo" "$TMP/hmg/mods/light-vibes" "$TMP/hmg/mods/off-mod"
echo "ok 1.18.0 -> 1.19.0" > "$NEM/update/last-result"
echo binary > "$NEM/update/backup/nemesis"
echo 1.18.0 > "$NEM/update/backup/version"
printf 'theme=dark\nupload_password=hunter2\n' > "$NEM/settings/garage"
printf 'name=Turn-by-Turn\npackage=projection.tbt\ndefault=1\n' > "$NEM/epp/switches/tbt"
printf 'name=Units\npackage=projection.tbt\n' > "$NEM/epp/switches/tbt_units"
echo tbt=0 > "$NEM/epp/settings"
printf 'Name:\tndevd\nCapEff:\t0000001fffffffff\n' > "$TMP/procfs/4242/status"
printf 'com.daudio.app.dipo\0' > "$TMP/procfs/77/cmdline"
echo up > "$TMP/net/wlan0/operstate"
printf '\n02:11:22:33:44:55\n02:11:22:33:44:66\n' > "$TMP/stations"
printf '{\n  "id": "light-vibes",\n  "name": "Light",\n  "version": "0.6.3"\n}\n' > "$TMP/hmg/mods/light-vibes/mod.json"
echo '{"id":"off-mod","version":"1.0"}' > "$TMP/hmg/mods/off-mod/mod.json"
: > "$TMP/hmg/mods/off-mod/.disabled"
printf '%s\n' "/dev/block/sda1 $USB vfat rw 0 0" "/dev/block/dm-1 $NEM/storage ext4 rw 0 0" > "$TMP/mounts_status"
echo wifi=1 > "$LIVE/settings"
echo bootA > "$LIVE/wifi.armed"
echo "Wi-Fi was already on." > "$LIVE/wifi.reason"
status() {
    NDEV_DATA_DIR="$LIVE" NDEV_PATH="$PATH" NDEV_LS="$BIN/ls" NDEV_PROC="$TMP/procfs" NDEV_NET="$TMP/net" \
        NDEV_PROC_MOUNTS="$TMP/mounts_status" NDEV_STATIONS="$TMP/stations" NDEV_SETTINGS="$BIN/settings" \
        NDEV_IPTABLES="$BIN/iptables" NDEV_TEE="$TMP/tee" sh "$ROOT/bin/ndev-status.sh" "$@"
}
mkdir -p "$TMP/tee"
contains "$(status)" "TEE device|Not listed" || fail "TEE found without a device"
mkdir "$TMP/tee/tee0"
# Opening it can start a log dump that resets the board.
if grep -rn '/dev/tee' "$ROOT/bin" "$ROOT/svc" "$ROOT/scripts" "$ROOT/native/app/src"; then fail "nDev must not touch the TEE device"; fi
out=$(status) || fail "status failed"
while IFS= read -r line; do
    case "
$out
" in
        *"
$line
"*) ;;
        *) fail "status lacks '$line': $out" ;;
    esac
done <<'EOF'
#NEMESIS
Version|1.19.0
Health|Safe mode tripped
Suspect package|Other App (other)
Failed services|other/svc
Last update|ok 1.18.0 -> 1.19.0
Update backup|Present, version 1.18.0
#LivePatch
Wrapper|Installed
Outputs|1 mounted, 1 farmed
Safe mode|Off
TEE device|Listed
#System
Connections|Wi-Fi on, ADB over USB on, ADB over Wi-Fi on
Storage|639 MB free on /data
Extra storage|2355 MB free on /oem_data
NEMESIS storage|Mounted
Apps folder|Folder on /data
Packages|2 installed
Damaged packages|other
USB drive|Connected
Log recording|capped
nDev service|stopped
Wi-Fi after restart|armed: Wi-Fi was already on.
Last screenshot|Failed: screencap: permission denied
Wi-Fi markers|armed
#Hygiene
Writable by every app|nem/autolock
Settings readable by apps|settings/garage
Secret-looking settings|garage:upload_password
ndev/ndevd|CAP_NET_ADMIN yes, CapEff 0000001fffffffff
#Mods
/system/app/One.apk|mounted
/system/lib/two.so|farmed
#HmgApi
HMG-API|Installed
light-vibes|0.6.3, enabled
off-mod|1.0, disabled
#Epp
Turn-by-Turn|0, projection.tbt
Units|0 (default), projection.tbt
#Platform
Interfaces|wlan0 up
Saved Wi-Fi|off
Saved hotspot|on
Hotspot clients|2
Custom firewall chains|NEM_WPP
CarPlay process|Running
Android Auto process|Not running
EOF
if contains "$out" hunter2 || contains "$out" 02:11:22; then fail "status shows a secret or an address"; fi
hygiene=${out#*"#Hygiene"}
contains "${hygiene%%"#Mods"*}" "Custom firewall chains|NEM_WPP" || fail "hygiene lacks the firewall chains: $out"
out=$(status --usb) || fail "status --usb failed: $out"
grep -qx '#Platform' "${out#saved=}" || fail "status not saved to USB: $out"

# Bundle: the added files, on top of what it collected before.
out=$(NDEV_DATA_DIR="$LIVE" sh "$ROOT/scripts/bundle.sh") || fail "bundle failed: $out"
bundle=${out#saved=}
has() { grep -qF "$2" "$bundle/$1" || fail "bundle $1 lacks: $2"; }
has 00-README.txt "WARNING: this folder contains device identifiers"
for f in 07-ndev.txt 08-wifi-trace.txt 10-update.txt 11-log-files.txt 12-usb-session.txt; do
    has 00-README.txt "$f"
done
has 02-state.txt "state=capped"
has 07-ndev.txt "Recording|capped"
has 07-ndev.txt "Wi-Fi was already on."
has 07-ndev.txt "err screencap: permission denied"
has 08-wifi-trace.txt "nDev-WiFi-20270101-100000-b1"
has 08-wifi-trace.txt "only line, no end"
has 10-update.txt "ok 1.18.0 -> 1.19.0"
has 10-update.txt "1.18.0"
has 11-log-files.txt "svc.log"
has 12-usb-session.txt "session line"
has logs/other/svc.log "package line"

echo "ndev-tools checks passed"
