#!/system/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# Print nDev's system status as "Title|Value" lines; "#Section" starts a section.
# With --usb, also save the lines to the USB drive and print "saved=<path>".
# Everything here only reads, and lists are cut short. Of other packages' settings only the names
# are printed, except EPP switches, which are on/off values.
export PATH=${NDEV_PATH:-/data/nemesis/bin:/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin}

N=${NDEV_NEMESIS:-/system/xbin/nemesis}
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
NR=${NDEV_NEMESIS_DIR:-/data/nemesis}
HMG=${NDEV_HMGAPI_DIR:-/data/hmgapi}
DF=${NDEV_DF:-df}
LS=${NDEV_LS:-ls}
SETTINGS=${NDEV_SETTINGS:-/system/bin/settings}
IPTABLES=${NDEV_IPTABLES:-/system/bin/iptables}
PROC=${NDEV_PROC:-/proc}
PROC_MOUNTS=${NDEV_PROC_MOUNTS:-/proc/mounts}
NET=${NDEV_NET:-/sys/class/net}
STATIONS=${NDEV_STATIONS:-/data/misc/wifi/all_sta.list}
TEE=${NDEV_TEE:-/sys/class/tee}
TOOLS="${0%/*}/ndev-tools.sh"
mkdir -p "$D" 2>/dev/null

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

# Lines from stdin as one short value: "a, b and 3 more", or "none".
csv() {
    list=""
    n=0
    while IFS= read -r item; do
        [ -n "$item" ] || continue
        n=$((n + 1))
        [ "$n" -gt 12 ] || list="${list:+$list, }$item"
    done
    [ "$n" -le 12 ] || list="$list and $((n - 12)) more"
    echo "${list:-none}"
}

# The value of a key=value file: file, key.
value_of() {
    [ -r "$1" ] || return 0
    while IFS='=' read -r key val; do
        if [ "$key" = "$2" ]; then
            echo "$val"
            return
        fi
    done < "$1"
}

# The first "key": value in JSON text. Enough for a mod's own id and version, which come first.
json_value() {
    rest=${1#*\"$2\"}
    [ "$rest" != "$1" ] || return 0
    rest=${rest#*:}
    while :; do
        case "$rest" in
            " "*) rest=${rest# } ;;
            *) break ;;
        esac
    done
    case "$rest" in
        \"*) rest=${rest#\"}; echo "${rest%%\"*}" ;;
    esac
}

update_text() {
    last=""
    { read -r last < "$NR/update/last-result"; } 2>/dev/null
    echo "Last update|${last:-no record}"
    if [ -f "$NR/update/backup/nemesis" ]; then
        last=""
        { read -r last < "$NR/update/backup/version"; } 2>/dev/null
        echo "Update backup|Present${last:+, version $last}"
    else
        echo "Update backup|None"
    fi
}

storage_layout() {
    space=$(free_of /oem_data)
    echo "Extra storage|${space:-unknown} free on /oem_data"
    found="Not mounted"
    while read -r dev mnt rest; do
        [ "$mnt" != "$NR/storage" ] || found=Mounted
    done < "$PROC_MOUNTS"
    echo "NEMESIS storage|$found"
    if [ -L "$NR/apps" ]; then
        found=$(cd -P "$NR/apps" 2>/dev/null && pwd)
        if [ -n "$found" ]; then echo "Apps folder|Link to $found"; else echo "Apps folder|Broken link"; fi
    elif [ -d "$NR/apps" ]; then
        echo "Apps folder|Folder on /data"
    else
        echo "Apps folder|Missing"
    fi
}

ndev_text() {
    phase=unknown
    sh "$TOOLS" state 2>/dev/null | while IFS='|' read -r key val; do
        case "$key" in
            Service) echo "nDev service|$val" ;;
            Wifi) phase=$val ;;
            WifiReason) echo "Wi-Fi after restart|$phase${val:+: $val}" ;;
            LastShot) [ -z "$val" ] || echo "Last screenshot|$val" ;;
        esac
    done
    marks=$(for f in armed run pending stop done; do
        [ ! -e "$D/wifi.$f" ] || echo "$f"
    done | csv)
    echo "Wi-Fi markers|$marks"
}

# Names in a folder that every app may read (r) or write (w): folder, r or w.
open_names() {
    "$LS" -l "$1/" 2>/dev/null | while read -r mode rest; do
        case "$2$mode" in
            r[-d]??????r*|w[-d]???????w*) ;;
            *) continue ;;
        esac
        name=${rest##* }
        case "$1/$name" in
            "$NR/logs"|"$NR/nemesis.log") continue ;; # NEMESIS opens these on purpose.
        esac
        echo "${1##*/}/$name"
    done
}

secret_names() {
    for f in "$NR/settings"/*; do
        [ -f "$f" ] || continue
        while IFS='=' read -r key val; do
            case "$key" in
                *[Pp][Aa][Ss][Ss]*|*[Tt][Oo][Kk][Ee][Nn]*|*[Ss][Ee][Cc][Rr][Ee][Tt]*|*[Hh][Ee][Aa][Dd][Ee][Rr]*|*[Aa][Pp][Ii]*[Kk][Ee][Yy]*|*[Pp][Ss][Kk]*)
                    echo "${f##*/}:$key" ;;
            esac
        done < "$f"
    done
}

# CAP_NET_ADMIN is bit 12: the lowest bit of the fourth hex digit from the right.
service_caps() {
    shown=0
    "$N" service list 2>/dev/null | while IFS='|' read -r name mode state pid; do
        [ "$state" = running ] || continue
        shown=$((shown + 1))
        [ "$shown" -le 12 ] || break
        cap=""
        while read -r key val; do
            [ "$key" != CapEff: ] || cap=$val
        done < "$PROC/$pid/status"
        case "$cap" in
            "") echo "$name|Capabilities unknown" ;;
            *[13579bdfBDF]???) echo "$name|CAP_NET_ADMIN yes, CapEff $cap" ;;
            *) echo "$name|CAP_NET_ADMIN no, CapEff $cap" ;;
        esac
    done 2>/dev/null
}

hygiene_text() {
    echo "#Hygiene"
    dirs="$NR $NR/settings $NR/epp $NR/backup $D"
    echo "Writable by every app|$(for f in $dirs; do open_names "$f" w; done | csv)"
    echo "Settings readable by apps|$(open_names "$NR/settings" r | csv)"
    echo "Secret-looking settings|$(secret_names | csv)"
    echo "Custom firewall chains|$chains"
    service_caps
}

mods_text() {
    echo "#Mods"
    n=0
    while read -r target state; do
        case "$target" in /*) ;; *) continue ;; esac
        n=$((n + 1))
        [ "$n" -gt 20 ] || echo "$target|$state"
    done <<EOF
$1
EOF
    [ "$n" -gt 0 ] || echo "LivePatch targets|none"
    [ "$n" -le 20 ] || echo "More targets|$((n - 20))"
}

hmgapi_text() {
    echo "#HmgApi"
    if [ ! -d "$HMG" ]; then
        echo "HMG-API|Not installed"
        return
    fi
    echo "HMG-API|Installed"
    n=0
    for f in "$HMG/mods"/*/mod.json; do
        [ -f "$f" ] || continue
        n=$((n + 1))
        [ "$n" -le 20 ] || continue
        text=$(dd if="$f" bs=4096 count=1 2>/dev/null)
        dir=${f%/*}
        id=$(json_value "$text" id)
        ver=$(json_value "$text" version)
        on=enabled
        [ ! -e "$dir/.disabled" ] || on=disabled
        echo "${id:-${dir##*/}}|${ver:-unknown version}, $on"
    done
    [ "$n" -gt 0 ] || echo "Mods|none"
    [ "$n" -le 20 ] || echo "More mods|$((n - 20))"
}

epp_text() {
    echo "#Epp"
    n=0
    for f in "$NR/epp/switches"/*; do
        [ -f "$f" ] || continue
        n=$((n + 1))
        [ "$n" -le 20 ] || continue
        key=${f##*/}
        name=$(value_of "$f" name)
        val=$(value_of "$NR/epp/settings" "$key")
        # Without a saved line the switch has its own default.
        if [ -z "$val" ]; then
            val=$(value_of "$f" default)
            val="${val:-0} (default)"
        fi
        owner=$(value_of "$f" package)
        echo "${name:-$key}|$val, ${owner:-unknown package}"
    done
    [ "$n" -gt 0 ] || echo "Switches|none"
    [ "$n" -le 20 ] || echo "More switches|$((n - 20))"
}

saved_radio() {
    case "$("$SETTINGS" get global "$1" 2>/dev/null)" in
        0) echo off ;;
        [1-9]) echo on ;;
        *) echo unknown ;;
    esac
}

interfaces() {
    for f in "$NET"/*; do
        name=${f##*/}
        case "$name" in
            wlan*|ap[0-9]*|p2p*|rmnet*|ncm*|usb*|rndis*|eth*|tether*) ;;
            *) continue ;;
        esac
        up=""
        { read -r up < "$f/operstate"; } 2>/dev/null
        echo "$name ${up:-unknown}"
    done
}

# How many phones are on the unit's hotspot. Their addresses stay out of the report.
station_count() {
    [ -r "$STATIONS" ] || { echo unknown; return; }
    n=0
    while read -r line; do
        [ -z "$line" ] || n=$((n + 1))
    done < "$STATIONS"
    echo "$n"
}

# Chains Android's own network service did not make.
custom_chains() {
    [ -x "$IPTABLES" ] || { echo unknown; return; }
    "$IPTABLES" -S 2>/dev/null | while read -r op chain rest; do
        [ "$op" = -N ] || continue
        case "$chain" in
            bw_*|fw_*|natctrl_*|oem_*|st_*|costly_*|penalty_box) ;;
            *) echo "$chain" ;;
        esac
    done
}

# Only whether Linux lists a TEE device; the name does not tell whether it is OP-TEE. NEVER open that
# device or ask OP-TEE for its log: the dump does not stop by itself and usually resets the whole board.
tee_state() {
    for f in "$TEE"/tee*; do
        [ ! -e "$f" ] || { echo Listed; return; }
    done
    echo "Not listed"
}

platform_text() {
    echo "#Platform"
    echo "TEE device|$(tee_state)"
    echo "Interfaces|$(interfaces | csv)"
    echo "Saved Wi-Fi|$(saved_radio wifi_on)"
    echo "Saved hotspot|$(saved_radio wifi_ap_on)"
    echo "Hotspot clients|$(station_count)"
    echo "Custom firewall chains|$chains"
    carplay="Not running"
    auto="Not running"
    for f in "$PROC"/[0-9]*; do
        line=""
        { read -r line < "$f/cmdline"; } 2>/dev/null
        case "$line" in
            com.daudio.app.dipo*) carplay=Running ;;
            com.hkmc.software.connectivity.androidauto*) auto=Running ;;
        esac
    done
    echo "CarPlay process|$carplay"
    echo "Android Auto process|$auto"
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
    suspect=""
    failed=""
    while IFS= read -r line; do
        case "$line" in
            last=*) suspect=${line#last=} ;;
            service=*) failed="$failed${line#service=}
" ;;
        esac
    done <<EOF
$h
EOF
    [ -z "$suspect" ] || echo "Suspect package|${suspect#*\|} (${suspect%%\|*})"
    echo "Failed services|$(echo "$failed" | csv)"
    update_text

    echo "#LivePatch"
    lp=$("$N" livepatch status 2>/dev/null)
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
    done <<EOF
$lp
EOF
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
    wifi=$(sh "$TOOLS" wifi-state)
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
    storage_layout

    # id|name|locked|types|version|description|icon|damaged
    packages=$("$N" pkg-list 2>/dev/null)
    count=0
    damaged=""
    while IFS='|' read -r id name locked types ver desc icon bad; do
        [ -n "$id" ] || continue
        count=$((count + 1))
        [ "$bad" != 1 ] || damaged="$damaged$id
"
    done <<EOF
$packages
EOF
    echo "Packages|$count installed"
    echo "Damaged packages|$(echo "$damaged" | csv)"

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
    ndev_text

    chains=$(custom_chains | csv) # For both Hygiene and Platform.
    hygiene_text
    mods_text "$lp"
    hmgapi_text
    epp_text
    platform_text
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
    status_text > "$F" && [ -s "$F" ] || {
        echo "Could not write to the USB drive."
        exit 1
    }
    sync
    echo "saved=$F"
    exit 0
fi

status_text
exit 0
