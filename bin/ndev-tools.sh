#!/system/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Print diagnostics as "#Section" and "Title|Value" lines, read or copy logs, or save a screenshot.
#   state                    live state as Key|Value lines, for the app to poll
#   logs-list                id|title|detail for each log source
#   logs-read <id> [lines]   the end of a source: 200 lines, at most 500 and 64 KB
#   logs-copy                the whole logs to a new folder on the USB drive; prints saved=<folder>
# Paths are overridable for host tests.
PATH=${NDEV_PATH:-/data/nemesis/bin:/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin${PATH:+:$PATH}}
export PATH
umask 022 # As in svc/ndevd.sh.

N=${NDEV_NEMESIS:-/system/xbin/nemesis}
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
PROC_MOUNTS=${NDEV_PROC_MOUNTS:-/proc/mounts}
DUMPSYS=${NDEV_DUMPSYS:-/system/bin/dumpsys}
IP=${NDEV_IP:-/system/bin/ip}
IFCONFIG=${NDEV_IFCONFIG:-/system/bin/ifconfig}
SCREENCAP=${NDEV_SCREENCAP:-/system/bin/screencap}
DF=${NDEV_DF:-df}
PROC=${NDEV_PROC:-/proc}
LS=${NDEV_LS:-ls}
GETPROP=${NDEV_GETPROP:-getprop}
BOOT_FILE=${NDEV_BOOT_FILE:-/proc/sys/kernel/random/boot_id}
NR=${NDEV_NEMESIS_DIR:-/data/nemesis}
HMG=${NDEV_HMGAPI_DIR:-/data/hmgapi}
COPY_FREE_KB=16384
# shortcut: a bigger recording is not copied, as it already is on the same drive and the app
# waits 5 minutes; copy it in the background if logs ever have to go to another drive.
COPY_REC_KB=262144
NL='
'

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

free_kb() {
    "$DF" "$1" 2>/dev/null | while read -r fs total used avail rest; do
        kb=$(kb_value "$avail") || continue
        echo "$kb"
        break
    done
}

# Total KB of a file, or of the files directly in a folder. The unit's ls -l prints mode, owner,
# group, size, date; others put a link count first. mksh arithmetic is 32-bit, so a size of 10 or
# more digits is split after the millions (1000000 / 1024 = 15625 / 16).
size_kb() {
    "$LS" -l "$1" 2>/dev/null | {
        sum=0
        while read -r mode a b c d rest; do
            case "$mode" in -*) ;; *) continue ;; esac
            case "$d" in ????-??-??) bytes=$c ;; *) bytes=$d ;; esac
            case "$bytes" in
                ''|*[!0-9]*) continue ;;
                ??????????*)
                    mb=${bytes%??????}
                    low=1${bytes#"$mb"}
                    sum=$((sum + (mb * 15625 + (low - 1000000) / 64) / 16 + 1))
                    ;;
                *) sum=$((sum + (bytes + 1023) / 1024)) ;;
            esac
        done
        echo "$sum"
    }
}

# A folder-name stamp that is valid on FAT even when the unit's date lacks format support.
stamp() {
    s=$(date +%Y%m%d-%H%M%S 2>/dev/null)
    case "$s" in
        ""|*[!0-9-]*) s=$(date +%s 2>/dev/null) ;;
    esac
    case "$s" in
        ""|*[!0-9-]*) s=00000000-000000 ;;
    esac
    echo "$s"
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

# The first line of one of nDev's state files, or nothing.
marker() {
    text=""
    { read -r text < "$D/$1"; } 2>/dev/null
    echo "$text"
}

# One Key|Value line; a bar inside the value would split it.
kv() {
    val=$2
    while :; do
        case "$val" in
            *\|*) val=${val%%\|*}/${val#*\|} ;;
            *) break ;;
        esac
    done
    echo "$1|$val"
}

service_state() {
    # shortcut: a hung service still counts as running; add a heartbeat in tmpfs if that ever happens.
    alive=$(marker service.alive)
    boot=$(cat "$BOOT_FILE" 2>/dev/null)
    pid=${alive#"${boot:-noboot} "}
    case "$pid" in ''|*[!0-9]*) echo stopped; return ;; esac
    if [ -d "$PROC/$pid" ]; then echo running; else echo stopped; fi
}

wifi_saved() {
    [ -r "$D/settings" ] || return 1
    while IFS='=' read -r k val; do
        [ "$k" = wifi ] || continue
        [ "$val" = 1 ]
        return
    done < "$D/settings"
    return 1
}

# The option may already be off while the check it started finishes its work.
wifi_phase() {
    if wifi_saved; then
        if [ -e "$D/wifi.pending" ]; then echo paused
        elif [ -e "$D/wifi.run" ]; then echo checking
        elif [ -s "$D/wifi.armed" ]; then echo armed
        else echo off
        fi
    elif [ -e "$D/wifi.run" ]; then echo checking
    else echo off
    fi
}

adb_usb_state() {
    conf=$("$GETPROP" persist.sys.usb.config 2>/dev/null)
    case ",$conf," in
        ,,) echo unknown ;;
        *,adb,*) echo on ;;
        *) echo off ;;
    esac
}

adb_tcp_state() {
    conf=$("$GETPROP" persist.service.adb.tcp.enable 2>/dev/null) || { echo unknown; return; }
    [ "$conf" != 1 ] || { echo on; return; }
    case "$("$GETPROP" service.adb.tcp.port 2>/dev/null)" in
        ''|0|-1) echo off ;;
        *) echo on ;;
    esac
}

owned() {
    if [ -e "$D/$1" ]; then echo 1; else echo 0; fi
}

state_text() {
    kv Service "$(service_state)"
    root=$(usb_root)
    if [ -n "$root" ]; then kv Usb connected; else kv Usb disconnected; fi

    rec=$(marker stream.state)
    rec=${rec#state=}
    case "$rec" in waiting|recording|partial|low_space|capped) ;; *) rec=off ;; esac
    kv Recording "$rec"
    dir=$(marker stream.dir)
    size=""
    if [ -n "$dir" ] && [ -d "$dir" ]; then size=$(human_kb "$(size_kb "$dir")"); else dir=""; fi
    kv RecordDir "$dir"
    kv RecordSize "$size"
    free=""
    [ -z "$root" ] || free=$(free_kb "$root")
    [ -z "$free" ] || free=$(human_kb "$free")
    kv UsbFree "$free"

    phase=$(wifi_phase)
    reason=$(marker wifi.reason)
    case "$phase" in
        off) reason="" ;;
        armed)
            # Switched on since this boot: what an earlier choice led to no longer applies.
            [ "$(marker wifi.armed)" != "$(cat "$BOOT_FILE" 2>/dev/null)" ] ||
                reason="Waiting for the next restart."
            ;;
    esac
    kv Wifi "$phase"
    kv WifiReason "$reason"

    kv AdbUsb "$(adb_usb_state)"
    kv AdbTcp "$(adb_tcp_state)"
    kv AdbUsbOwned "$(owned adb_usb_owned)"
    kv AdbTcpOwned "$(owned adb_tcp_owned)"
    # The service keeps this marker for as long as it keeps the screen awake.
    if [ -e "$D/stay_prev" ]; then kv StayAwake on; else kv StayAwake off; fi

    shot=$(marker last_shot)
    case "$shot" in
        "ok "*) shot="Saved ${shot##*/}" ;;
        "err "*) shot="Failed: ${shot#err }" ;;
        *) shot="" ;;
    esac
    kv LastShot "$shot"
}

# The last existing path of a glob: the names carry a stamp that sorts by time.
last_of() {
    last=""
    for f in "$@"; do
        [ ! -e "$f" ] || last=$f
    done
    echo "$last"
}

recorder_dir() {
    dir=$(marker stream.dir)
    if [ -n "$dir" ] && [ -d "$dir" ]; then echo "$dir"; return; fi
    root=$(usb_root) || return 0
    last_of "$root"/NEMESIS-logs-*
}

wifi_trace_file() {
    root=$(usb_root) || return 0
    last_of "$root"/nDev-WiFi-*/wifi.log
}

own_logs() {
    for f in "$NR/logs/ndev"/*.log* "$NR/nemesis.log"; do
        [ ! -f "$f" ] || echo "$f"
    done
}

package_logs() {
    for f in "$NR/logs"/*/*.log* "$NR/logs"/*.log* "$HMG/logs"/*/*.log* "$HMG/logs"/*.log*; do
        case "$f" in "$NR/logs/ndev/"*) continue ;; esac
        [ ! -f "$f" ] || echo "$f"
    done
}

# Adds up paths read from stdin: "<files> <KB>".
total_of() {
    count=0
    total=0
    while IFS= read -r f; do
        count=$((count + 1))
        total=$((total + $(size_kb "$f")))
    done
    echo "$count $total"
}

logs_list() {
    dir=$(recorder_dir)
    detail="Not available"
    [ -z "$dir" ] || detail="${dir##*/}, $(human_kb "$(size_kb "$dir")")"
    kv "recorder|Recorded logs" "$detail"

    file=$(wifi_trace_file)
    detail="Not available"
    if [ -n "$file" ]; then
        dir=${file%/*}
        detail="${dir##*/}, $(human_kb "$(size_kb "$file")")"
    fi
    kv "wifi|Wi-Fi startup trace" "$detail"

    sum=$(own_logs | total_of)
    detail="Not available"
    [ "${sum%% *}" = 0 ] || detail="Files: ${sum%% *}, $(human_kb "${sum#* }")"
    kv "ndev|nDev and NEMESIS" "$detail"

    sum=$(package_logs | total_of)
    detail="Not available"
    [ "${sum%% *}" = 0 ] || detail="Files: ${sum%% *}, $(human_kb "${sum#* }")"
    kv "packages|Package logs" "$detail"
}

# The end of one file, whatever its size: file, lines, KB.
# shortcut: the unit's dd cannot seek past 2 GB; such a file shows as empty here, copy it instead.
tail_file() {
    skip=$(($(size_kb "$1") - $3))
    [ "$skip" -gt 0 ] || skip=0
    part="$D/.log.$$"
    dd if="$1" bs=1024 skip="$skip" count="$3" > "$part" 2>/dev/null
    have=0
    while IFS= read -r line || [ -n "$line" ]; do
        have=$((have + 1))
    done < "$part"
    drop=$((have - $2))
    # Reading from the middle of the file starts inside a line.
    if [ "$drop" -le 0 ] && [ "$skip" -gt 0 ] && [ "$have" -gt 1 ]; then drop=1; fi
    if [ "$have" -gt 0 ]; then
        {
            while [ "$drop" -gt 0 ]; do
                IFS= read -r line
                drop=$((drop - 1))
            done
            cat
        } < "$part"
    else
        echo "(nothing to show)"
    fi
    rm -f "$part"
}

# The most recently written of the given files, newest first: count, files.
newest() {
    left=$1
    shift
    seen="|"
    while [ "$left" -gt 0 ]; do
        pick=""
        for f in "$@"; do
            case "$seen" in *"|$f|"*) continue ;; esac
            if [ -z "$pick" ] || [ "$f" -nt "$pick" ]; then pick=$f; fi
        done
        [ -n "$pick" ] || break
        echo "$pick"
        seen="$seen$pick|"
        left=$((left - 1))
    done
}

# The ends of several files under their names, within the given lines (4 or more) and 64 KB in
# all: lines, files. Files that do not fit are left out, so the caller puts the best ones first.
tail_files() {
    lines=$1
    shift
    max=$((lines / 4))
    [ "$max" -le "$#" ] || max=$#
    [ "$max" -le 8 ] || max=8
    each=$((lines / max - 2)) # A blank line and the name.
    kb_each=$(((64 - max) / max)) # Leaves 1 KB for each name.
    for f in "$@"; do
        [ "$max" -gt 0 ] || break
        max=$((max - 1))
        title=${f#"$NR/"}
        echo
        echo "== $title =="
        tail_file "$f" "$each" "$kb_each"
    done
}

logs_read() {
    lines=${2:-200}
    case "$lines" in
        *[!0-9]*|0*) lines=200 ;;
        ????*) lines=500 ;;
    esac
    [ "$lines" -le 500 ] || lines=500
    case "$1" in
        recorder)
            dir=$(recorder_dir)
            oldifs=$IFS
            IFS=$NL # File names may hold spaces.
            set --
            for b in main system crash kernel; do
                f=$(last_of "$dir/$b.log" "$dir/$b"-*.log) # The newest part of a long log.
                [ ! -s "$f" ] || set -- "$@" "$f"
            done
            IFS=$oldifs
            none="No recorded logs on the USB drive."
            ;;
        wifi)
            file=$(wifi_trace_file)
            set --
            [ -z "$file" ] || set -- "$file"
            none="No Wi-Fi startup trace on the USB drive."
            ;;
        ndev)
            files=$(own_logs)
            oldifs=$IFS
            IFS=$NL
            set -f # A name like app[1].log is not a pattern.
            set -- $files
            if [ "$#" -ne 0 ]; then
                set -- $(newest 8 "$@")
            fi
            set +f
            IFS=$oldifs
            none="No nDev or NEMESIS log yet."
            ;;
        packages)
            files=$(package_logs)
            oldifs=$IFS
            IFS=$NL
            set -f
            set -- $files
            if [ "$#" -ne 0 ]; then
                set -- $(newest 8 "$@")
            fi
            set +f
            IFS=$oldifs
            none="No package logs yet."
            ;;
        usb-session) # For the bundle; the app sees it among the package logs.
            set -- "$NR/logs/usb-session.log"
            [ -f "$1" ] || set --
            none="No USB session log yet."
            ;;
        *)
            echo "usage: ndev-tools.sh logs-read recorder|wifi|ndev|packages [lines]" >&2
            return 2
            ;;
    esac
    if [ "$#" -eq 0 ]; then
        echo "$none"
    elif [ "$#" -eq 1 ] || [ "$lines" -lt 4 ]; then # Too few lines for names.
        tail_file "$1" "$lines" 64
    else
        tail_files "$lines" "$@"
    fi
    return 0
}

# "<file>|<path in the copy>" for everything logs-copy takes.
copy_list() {
    if [ -n "$rec" ] && [ "$rec_kb" -le "$COPY_REC_KB" ]; then
        for f in "$rec"/*; do
            [ ! -f "$f" ] || echo "$f|recorder/${f##*/}"
        done
    fi
    [ -z "$trace" ] || echo "$trace|wifi/wifi.log"
    own_logs | while IFS= read -r f; do
        echo "$f|ndev/${f##*/}"
    done
    package_logs | while IFS= read -r f; do
        case "$f" in
            "$NR/logs/"*) to=packages/${f#"$NR/logs/"} ;;
            *) to=hmgapi/${f#"$HMG/logs/"} ;;
        esac
        echo "$f|$to"
    done
}

logs_copy() {
    root=$(usb_root) || {
        echo "No USB drive connected."
        return 1
    }
    rec=$(recorder_dir)
    rec_kb=0
    [ -z "$rec" ] || rec_kb=$(size_kb "$rec")
    trace=$(wifi_trace_file)
    list=$(copy_list)
    if [ -z "$list" ] && [ -z "$rec" ]; then
        echo "No logs to copy."
        return 1
    fi
    sum=$(echo "$list" | while IFS='|' read -r f to; do echo "$f"; done | total_of)
    need=$((${sum#* } + COPY_FREE_KB))
    free=$(free_kb "$root")
    if [ -n "$free" ] && [ "$free" -lt "$need" ]; then
        echo "Not enough space on the USB drive: $(human_kb "$free") free, $(human_kb "$need") needed."
        return 1
    fi

    name="nDev-logs-$(stamp)"
    out="$root/$name"
    n=1
    until mkdir "$out" 2>/dev/null; do
        out="$root/$name-$n"
        n=$((n + 1))
        if [ "$n" -gt 500 ]; then
            echo "Cannot create a folder on the USB drive."
            return 1
        fi
    done
    {
        echo "nDev log copy"
        echo "============="
        echo "created: $(date)"
        echo "WARNING: these logs are NOT redacted. They can contain network names, addresses,"
        echo "device identifiers, phone names and locations. Review them before sharing."
        echo
        echo "recorder/   recorded logs (Record logs to USB)"
        echo "wifi/       the last Wi-Fi startup trace"
        echo "ndev/       nDev service log and NEMESIS log"
        echo "packages/   NEMESIS package logs"
        echo "hmgapi/     HMG-API logs"
        echo "A folder is missing when it had nothing to copy."
        if [ "$rec_kb" -gt "$COPY_REC_KB" ]; then
            echo
            echo "The recorded logs ($(human_kb "$rec_kb")) are already complete on this drive and were"
            echo "not copied again: ${rec##*/}"
        fi
    } 2>/dev/null > "$out/README.txt"

    while IFS='|' read -r f to; do
        [ -n "$f" ] || continue
        # Once the drive is unplugged, the same path would be the unit's own memory.
        [ -s "$out/README.txt" ] || break
        mkdir -p "$out/${to%/*}" 2>/dev/null
        # A log that was rotated away meanwhile is no failure.
        if ! { cat "$f" > "$out/$to"; } 2>/dev/null && [ -r "$f" ]; then
            echo "Copy stopped at $to. ${out##*/} is incomplete: the USB drive may be full or unplugged."
            return 1
        fi
    done <<EOF
$list
EOF
    sync
    if [ ! -s "$out/README.txt" ]; then
        echo "Could not write to the USB drive."
        return 1
    fi
    echo "saved=$out"
}

take_screenshot() {
    root=$(usb_root) || {
        echo "No USB drive connected."
        return 1
    }
    out="$root/ndev-screenshot-$(stamp).png"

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

# The steering-wheel key has no screen for its result: keep the last one for the app.
screenshot() {
    result=$(take_screenshot)
    rc=$?
    echo "$result"
    if [ "$rc" -eq 0 ]; then result="ok ${result#saved=}"; else result="err $result"; fi
    { echo "$result" > "$D/last_shot" && chmod 644 "$D/last_shot"; } 2>/dev/null
    return "$rc"
}

case "${1:-}" in
    services) services_text ;;
    storage) storage_text ;;
    network) network_text ;;
    wifi-state) wifi_state ;;
    screenshot) screenshot ;;
    state) state_text ;;
    logs-list) logs_list ;;
    logs-read) logs_read "${2:-}" "${3:-}" ;;
    logs-copy) logs_copy ;;
    *)
        echo "usage: ndev-tools.sh services|storage|network|wifi-state|screenshot|state|logs-list|logs-read <id> [lines]|logs-copy" >&2
        exit 2
        ;;
esac
exit $?
