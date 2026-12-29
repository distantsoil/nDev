#!/system/bin/sh
# Print nDev's system status as "Title|Value" lines; "#Section" starts a section.
# With --usb, also save the lines to the USB drive and print "saved=<path>".
export PATH=${NDEV_PATH:-/data/nemesis/bin:/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin}

N=/system/xbin/nemesis
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
DF=${NDEV_DF:-df}
mkdir -p "$D" 2>/dev/null

usb_root() {
    [ -r /proc/mounts ] || return 1
    while read -r dev mnt rest; do
        case "$dev" in
            /dev/block/*) ;;
            *) continue ;;
        esac
        case "$mnt" in
            /storage/usb[0-9]*|/mnt/media_rw/usb*|/storage/udisk[0-9]*|/mnt/udisk[0-9]*)
                echo "$mnt"
                return 0
                ;;
        esac
    done < /proc/mounts
    return 1
}

kb_value() {
    v=$1
    mult=1
    case "$v" in
        *[Kk]) mult=1; v=${v%?} ;;
        *[Mm]) mult=1024; v=${v%?} ;;
        *[Gg]) mult=1048576; v=${v%?} ;;
    esac
    case "$v" in
        ''|*[!0-9.]*|*.*.*|.*|*.) return 1 ;;
    esac
    int=${v%%.*}
    frac=""
    case "$v" in
        *.*) frac=${v#*.} ;;
    esac
    case "$int" in
        ''|*[!0-9]*) return 1 ;;
    esac
    while :; do
        case "$int" in
            0?*) int=${int#0} ;;
            *) break ;;
        esac
    done
    f=0
    scale=100
    while [ -n "$frac" ] && [ "$scale" -gt 0 ]; do
        d=${frac%"${frac#?}"}
        case "$d" in
            ''|*[!0-9]*) return 1 ;;
        esac
        f=$((f + d * scale))
        scale=$((scale / 10))
        frac=${frac#?}
    done
    echo $(( int * mult + f * mult / 1000 ))
}

free_of() {
    "$DF" "$1" 2>/dev/null | while read -r fs total used avail rest; do
        kb=$(kb_value "$avail") || continue
        echo "$((kb / 1024)) MB"
        break
    done
}

status_text() {
    echo "#NEMESIS"

    v=$("$N" version 2>/dev/null)
    [ -n "$v" ] || v=unknown
    echo "Version|$v"

    read -r up rest < /proc/uptime 2>/dev/null
    case "$up" in
        *.*) up=${up%%.*} ;;
    esac
    case "$up" in
        ''|*[!0-9]*) up=0 ;;
    esac
    echo "Boot|$((up / 60)) minutes"

    h=$("$N" health 2>/dev/null)
    case "$h" in
        *safe=0*) echo "Health|Safe mode off" ;;
        *safe=1*) echo "Health|Safe mode on" ;;
        *safe=*) echo "Health|Safe mode tripped" ;;
        *) echo "Health|unknown" ;;
    esac

    echo "#LivePatch"
    "$N" livepatch status 2>/dev/null > "$D/.status.lp"
    wrapper=0
    mounted=0
    farmed=0
    safe=0
    while read -r a b; do
        case "$a" in
            wrapper=1) wrapper=1 ;;
        esac
        case "$b" in
            safe=1) safe=1 ;;
            mounted) mounted=$((mounted + 1)) ;;
            farmed) farmed=$((farmed + 1)) ;;
        esac
    done < "$D/.status.lp"
    rm -f "$D/.status.lp"
    if [ "$wrapper" = 1 ]; then
        echo "Wrapper|Installed"
    else
        echo "Wrapper|Not installed"
    fi
    echo "Outputs|$mounted mounted, $farmed farmed"
    if [ "$safe" = 1 ]; then
        echo "Safe mode|On"
    else
        echo "Safe mode|Off"
    fi

    echo "#System"
    wifi=$(sh "${0%/*}/ndev-tools.sh" wifi-state)
    wifi=${wifi:-unknown}
    adb_usb=off
    adb_tcp=off
    adb=$("$N" adb status 2>/dev/null)
    case "$adb" in
        *usb=on*) adb_usb=on ;;
    esac
    case "$adb" in
        *tcp=on*) adb_tcp=on ;;
    esac
    echo "Connections|Wi-Fi $wifi, ADB over USB $adb_usb, ADB over Wi-Fi $adb_tcp"

    data_space=$(free_of /data)
    [ -n "$data_space" ] || data_space=unknown
    echo "Storage|$data_space free on /data"

    packages=$("$N" pkg-list 2>/dev/null)
    count=0
    if [ -n "$packages" ]; then
        print -r -- "$packages" > "$D/.pkglist"
        while read -r line; do
            [ -n "$line" ] && count=$((count + 1))
        done < "$D/.pkglist"
        rm -f "$D/.pkglist"
    fi
    echo "Packages|$count installed"

    if usb_root >/dev/null; then
        echo "USB drive|Connected"
    else
        echo "USB drive|Not connected"
    fi
    st=$(cat "$D/stream.state" 2>/dev/null)
    case "$st" in
        state=*) echo "Log recording|${st#state=}" ;;
        *) echo "Log recording|off" ;;
    esac
}

if [ "$1" = "--usb" ]; then
    ROOT=$(usb_root) || {
        echo "No USB drive connected."
        exit 1
    }
    STAMP=$(date +%Y%m%d-%H%M%S 2>/dev/null)
    case "$STAMP" in
        ""|*[!0-9-]*) STAMP=00000000-000000 ;;
    esac
    F="$ROOT/NEMESIS-status-$STAMP.txt"
    out=$(status_text)
    print -r -- "$out" > "$F" || exit 1
    sync
    echo "saved=$F"
    exit 0
fi

status_text
exit 0
