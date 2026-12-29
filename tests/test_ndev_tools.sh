#!/bin/sh
# Host check for bin/ndev-tools.sh using fake NEMESIS and Android tools.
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
chmod +x "$BIN/nemesis" "$BIN/dumpsys" "$BIN/ip" "$BIN/ifconfig" "$BIN/screencap" "$BIN/df"

export NDEV_NEMESIS="$BIN/nemesis"
export NDEV_DATA_DIR="$TMP/data"
export NDEV_PROC_MOUNTS="$PROC"
export NDEV_DUMPSYS="$BIN/dumpsys"
export NDEV_IP="$BIN/ip"
export NDEV_IFCONFIG="$BIN/ifconfig"
export NDEV_SCREENCAP="$BIN/screencap"
export NDEV_DF="$BIN/df"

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

rc=0
out=$(NDEV_PROC_MOUNTS="$NOPROC" sh "$ROOT/bin/ndev-tools.sh" screenshot 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "screenshot without USB succeeded"
[ "$out" = "No USB drive connected." ] || fail "no-USB screenshot reason wrong: $out"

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

echo "ndev-tools checks passed"
