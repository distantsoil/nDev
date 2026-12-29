#!/system/bin/sh
# Print diagnostics as "#Section" and "Title|Value" lines, or save a screenshot.
# Paths are overridable for host tests.
PATH=${NDEV_PATH:-/data/nemesis/bin:/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin${PATH:+:$PATH}}
export PATH

N=${NDEV_NEMESIS:-/system/xbin/nemesis}
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
PROC_MOUNTS=${NDEV_PROC_MOUNTS:-/proc/mounts}
DUMPSYS=${NDEV_DUMPSYS:-/system/bin/dumpsys}
IP=${NDEV_IP:-/system/bin/ip}
IFCONFIG=${NDEV_IFCONFIG:-/system/bin/ifconfig}
SCREENCAP=${NDEV_SCREENCAP:-/system/bin/screencap}
DF=${NDEV_DF:-df}

usb_root() {
    [ -r "$PROC_MOUNTS" ] || return 1
    while read -r dev mnt rest; do
        case "$dev" in
            /dev/block/*) ;;
            *) continue ;;
        esac
        [ -n "$mnt" ] || continue
        # A non-default mount table is a host test; accept its temp mount point.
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

human_bytes() {
    case "$1" in
        ''|*[!0-9]*)
            echo "0 KB"
            return
            ;;
        ??????????*)
            # >9 digits: derive MB from leading millions to stay 32-bit.
            prefix=${1%??????}
            echo "$(( prefix * 125 / 131 )) MB"
            return
            ;;
    esac
    if [ "$1" -ge 1048576 ]; then
        whole=$(( $1 / 1048576 ))
        rem=$(( $1 % 1048576 ))
        frac=$(( rem * 10 / 1048576 ))
        unit=MB
    elif [ "$1" -ge 1024 ]; then
        whole=$(( $1 / 1024 ))
        rem=$(( $1 % 1024 ))
        frac=$(( rem * 10 / 1024 ))
        unit=KB
    else
        whole=0
        frac=$(( $1 * 10 / 1024 ))
        unit=KB
    fi
    if [ "$frac" = 0 ]; then
        echo "$whole $unit"
    else
        echo "$whole.$frac $unit"
    fi
}

human_kb() {
    case "$1" in
        ''|*[!0-9]*) echo "0 KB"; return ;;
    esac
    if [ "$1" -lt 1024 ]; then
        echo "$1 KB"
        return
    fi
    if [ "$1" -ge 1048576 ]; then
        div=1048576
        unit=GB
    else
        div=1024
        unit=MB
    fi
    whole=$(( $1 / div ))
    rem=$(( $1 % div ))
    frac=$(( (rem * 10 + div / 2) / div ))
    if [ "$frac" -ge 10 ]; then
        whole=$((whole + 1))
        frac=0
    fi
    if [ "$frac" = 0 ]; then
        echo "$whole $unit"
    else
        echo "$whole.$frac $unit"
    fi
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
    # Cap values that could overflow mksh 32-bit arithmetic and look low.
    case "$mult" in
        1048576)
            case "$int" in
                ?????*) int=2000 ;;
                *) [ "$int" -le 2000 ] || int=2000 ;;
            esac
            ;;
        1024)
            case "$int" in
                ???????*) int=2000000 ;;
                *) [ "$int" -le 2000000 ] || int=2000000 ;;
            esac
            ;;
        *)
            case "$int" in
                ??????????*) int=2000000000 ;;
            esac
            ;;
    esac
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

df_kb() {
    "$DF" "$1" 2>/dev/null | while read -r fs total used rest; do
        used_kb=$(kb_value "$used") || continue
        total_kb=$(kb_value "$total") || continue
        echo "$used_kb $total_kb"
        break
    done
}

first_line() {
    first=""
    IFS= read -r first <<EOF
$1
EOF
    echo "$first"
}

services_text() {
    echo "#Services"
    "$N" service list 2>/dev/null | while IFS='|' read -r name mode state pid; do
        case "$name" in
            ""|nemesis:*) continue ;;
        esac
        [ -n "$state" ] || continue
        echo "$name|$state, $mode, PID $pid"
    done
    return 0
}

storage_text() {
    echo "#Storage"
    used_data=0
    total_data=0
    used_own=0
    total_own=0
    pair=$(df_kb /data)
    if [ -n "$pair" ]; then
        used_data=${pair%% *}
        total_data=${pair#* }
    fi
    pair=$(df_kb /data/nemesis/storage)
    [ -n "$pair" ] || pair=$(df_kb /oem_data)
    if [ -n "$pair" ]; then
        used_own=${pair%% *}
        total_own=${pair#* }
    fi
    echo "Summary|$(human_kb $((used_data + used_own))) used of $(human_kb $((total_data + total_own)))|$used_data|$total_data|$used_own|$total_own"
    "$N" storage 2>/dev/null | while IFS='|' read -r kind a b c; do
        case "$kind" in
            cache)
                [ -n "$a" ] || continue
                echo "Cache|$(human_bytes "$a") / $(human_bytes "$b")|$a|$b"
                ;;
            nemesis)
                [ -n "$a" ] || continue
                echo "NEMESIS|$(human_bytes "$a") / $(human_bytes "$b")|$a|$b"
                ;;
            package)
                [ -n "$a" ] || continue
                echo "Package $a|$(human_bytes "$b") / $(human_bytes "$c")|$b|$c"
                ;;
        esac
    done
    return 0
}

wifi_state() {
    "$DUMPSYS" wifi 2>/dev/null | while IFS= read -r line; do
        case "$line" in
            "Wi-Fi is enabled") echo on; break ;;
            "Wi-Fi is disabled") echo off; break ;;
            "Wi-Fi is enabling") echo enabling; break ;;
            "Wi-Fi is disabling") echo disabling; break ;;
            "Wi-Fi is "*) echo unknown; break ;;
        esac
    done
}

network_text() {
    echo "#Network"

    wifi=$(wifi_state)
    wifi=${wifi:-unknown}
    echo "Wi-Fi|$wifi"

    addr=""
    found=$("$IP" -4 addr show wlan0 2>/dev/null)
    case "$found" in
        *"inet "*)
            addr=${found#*inet }
            addr=${addr%% *}
            addr=${addr%%/*}
            ;;
    esac
    if [ -z "$addr" ]; then
        found=$("$IFCONFIG" wlan0 2>/dev/null)
        case "$found" in
            *"inet addr:"*)
                addr=${found#*inet addr:}
                addr=${addr%% *}
                ;;
            *" ip "*)
                addr=${found#* ip }
                addr=${addr%% *}
                ;;
            *"inet "*)
                addr=${found#*inet }
                addr=${addr%% *}
                addr=${addr%%/*}
                ;;
        esac
    fi
    case "$addr" in
        ''|*[!0-9.]*) addr=none ;;
    esac
    [ "$wifi" = on ] || addr=none
    echo "Wi-Fi IPv4|$addr"

    adb_usb=unknown
    adb_tcp=unknown
    adb_ip=""
    adb_port=""
    found=$("$N" adb status 2>/dev/null)
    while IFS='=' read -r key val; do
        case "$key" in
            usb) adb_usb=$val ;;
            tcp) adb_tcp=$val ;;
            ip) adb_ip=$val ;;
            port) adb_port=$val ;;
        esac
    done <<EOF
$found
EOF
    [ -n "$adb_usb" ] || adb_usb=unknown
    [ -n "$adb_tcp" ] || adb_tcp=unknown
    [ -n "$adb_ip" ] || adb_ip=none
    [ -n "$adb_port" ] || adb_port=none
    echo "ADB over USB|$adb_usb"
    echo "ADB over Wi-Fi|$adb_tcp"
    echo "ADB IP|$adb_ip"
    echo "ADB port|$adb_port"

    if usb_root >/dev/null; then
        echo "USB drive|Connected"
    else
        echo "USB drive|Not connected"
    fi
}

screenshot() {
    root=$(usb_root) || {
        echo "No USB drive connected."
        return 1
    }
    stamp=$(date +%Y%m%d-%H%M%S 2>/dev/null)
    case "$stamp" in
        ""|*[!0-9-]*) stamp=$(date +%s 2>/dev/null) ;;
    esac
    case "$stamp" in
        ""|*[!0-9-]*) stamp=00000000-000000 ;;
    esac
    out="$root/ndev-screenshot-$stamp.png"

    err=$("$SCREENCAP" -p 2>&1 > "$out")
    rc=$?
    if [ "$rc" -ne 0 ] || [ ! -s "$out" ]; then
        rm -f "$out" 2>/dev/null
        reason=$(first_line "$err")
        if [ -z "$reason" ]; then
            if [ "$rc" -eq 0 ]; then
                reason="Screenshot is empty."
            else
                reason="Screenshot failed."
            fi
        fi
        echo "$reason"
        return 1
    fi

    chmod 644 "$out" 2>/dev/null
    sync 2>/dev/null
    echo "saved=$out"
    return 0
}

case "${1:-}" in
    services) services_text ;;
    storage) storage_text ;;
    network) network_text ;;
    wifi-state) wifi_state ;;
    screenshot) screenshot ;;
    *)
        echo "usage: ndev-tools.sh services|storage|network|screenshot" >&2
        exit 2
        ;;
esac
exit $?
