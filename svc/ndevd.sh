#!/system/bin/sh
# Copyright 2026 distantsoil
# SPDX-License-Identifier: AGPL-3.0-only
# nDev root service.
#   ndevd.sh            run as the NEMESIS service (svc/ndevd.sh, mode=restart)
#   ndevd.sh stop       stop the capture children; used during uninstall
#   ndevd.sh restore    stop children and restore ADB/logcat; leave live Wi-Fi alone
#   ndevd.sh restore update   same, but keep the settings and what they switched on
#
# Settings live in /data/nemesis/ndev/settings as key=value lines, written by the app through
# `nemesis root -c`. This service polls the file, applies changes and records logs to a USB
# drive when record_logs=1, up to record_cap_mb and record_cap_min when those are not 0.
# No root-only tool that the head unit does not ship is used.
# For bin/ndev-tools.sh state it keeps service.alive (boot ID and PID, once), stream.state
# and wifi.reason (one plain line about the last Wi-Fi startup check).
# Hotkey watcher: holding KEY_MUTE takes a screenshot via ndev-tools.sh.
#   NDEV_GETEVENT   getevent binary (default /system/bin/getevent)
#   NDEV_APP_DIR    installed app directory (default from this script path)
#   NDEV_SHOT_HOLD  seconds KEY_MUTE must be held (default 2)
# Wi-Fi at startup: one guarded attempt per cold boot by bin/wifi-boot.jar (native/WifiBoot.java),
# only for a choice saved during an earlier boot (wifi.armed) and only inside the boot window.
#   NDEV_WIFI_WINDOW  seconds after boot in which a first radio change may start (default 300)
export PATH=${NDEV_PATH:-/data/nemesis/bin:/sbin:/vendor/bin:/system/sbin:/system/bin:/system/xbin}
umask 022 # NEMESIS starts services with umask 0, which would let any app write these files.

N=/system/xbin/nemesis
D=${NDEV_DATA_DIR:-/data/nemesis/ndev}
S=$D/settings
ST=$D/stream.state
SD=$D/stream.dir
SP=$D/stream.pids
SB=$D/stream.start
ADB_USB_MARK=$D/adb_usb_owned
ADB_TCP_MARK=$D/adb_tcp_owned
LOGCAT_MARK=$D/logcat_owned
OPEN_MARK=$D/open.done
STAY_MARK=$D/stay_prev
AP_MARK=$D/wifi_ap_owned
AM=${NDEV_AM:-/system/bin/am}
GETPROP=${NDEV_GETPROP:-getprop}
SETTINGS=${NDEV_SETTINGS:-/system/bin/settings}
SVC=${NDEV_SVC:-/system/bin/svc}
DUMPSYS=${NDEV_DUMPSYS:-/system/bin/dumpsys}
LOGCAT=${NDEV_LOGCAT:-/system/bin/logcat}
DMESG=${NDEV_DMESG:-dmesg}
CAT=${NDEV_CAT:-/system/bin/cat}
WIFI_WINDOW=${NDEV_WIFI_WINDOW:-300}
DF=${NDEV_DF:-df}
LS=${NDEV_LS:-ls}
BOOT_FILE=${NDEV_BOOT_FILE:-/proc/sys/kernel/random/boot_id}
BOOT_ID=$(cat "$BOOT_FILE" 2>/dev/null)
STREAM_ID=${BOOT_ID:-noboot}
MIN_FREE_KB=262144
GETEVENT=${NDEV_GETEVENT:-/system/bin/getevent}
SHOT_HOLD=${NDEV_SHOT_HOLD:-2}
LOG_BIN=${NDEV_LOG_BIN:-/system/bin/log}
case "$0" in
    */*) APP_DIR=$(cd "${0%/*}/.." 2>/dev/null && pwd) ;;
    *) APP_DIR="" ;;
esac
[ -n "$APP_DIR" ] || APP_DIR=/data/nemesis/apps/ndev
APP_DIR=${NDEV_APP_DIR:-$APP_DIR}
TOOLS="$APP_DIR/bin/ndev-tools.sh"

main_pid=""
sys_pid=""
radio_pid=""
events_pid=""
crash_pid=""
kmsg_pid=""
retry_in=0
hotkey_pid=""
ap_tried=""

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
    # Cap giant G values so mksh 32-bit arithmetic cannot overflow and look low.
    if [ "$mult" = 1048576 ]; then
        case "$int" in
            ?????*) int=2000 ;;
            *)
                [ "$int" -le 2000 ] || int=2000
                ;;
        esac
    fi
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

free_kb() {
    "$DF" "$1" 2>/dev/null | while read -r fs total used avail rest; do
        kb=$(kb_value "$avail") || continue
        echo "$kb"
        break
    done
}

is_low_space() {
    kb=$(free_kb "$1")
    case "$kb" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ "$kb" -lt "$MIN_FREE_KB" ]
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

# Sets v to the saved value, or to the default when the key is missing.
read_setting() {
    case "$1" in
        ccnc_style) v=1 ;;
        *) v=0 ;;
    esac
    [ -r "$S" ] || return 0
    while IFS='=' read -r k val; do
        if [ "$k" = "$1" ]; then
            v=$val
            break
        fi
    done < "$S"
}

setting() {
    read_setting "$1"
    case "$v" in
        1) echo 1 ;;
        *) echo 0 ;;
    esac
}

setting_value() {
    read_setting "$1"
    echo "$v"
}

# Which process is the service, written once: no clock to jump and no flash write each second.
mark_alive() {
    echo "$STREAM_ID $$" > "$D/service.alive"
    chmod 644 "$D/service.alive" 2>/dev/null
}

set_state() {
    now=$(cat "$ST" 2>/dev/null)
    [ "$now" != "state=$1" ] || return 0
    echo "state=$1" > "$ST"
    chmod 644 "$ST" 2>/dev/null
}

adb_usb_on_now() {
    case ",$("$GETPROP" persist.sys.usb.config 2>/dev/null)," in
        *,adb,*) return 0 ;;
    esac
    return 1
}

adb_tcp_on_now() {
    [ "$("$GETPROP" persist.service.adb.tcp.enable 2>/dev/null)" = "1" ] && return 0
    case "$("$GETPROP" service.adb.tcp.port 2>/dev/null)" in
        ''|0|-1) return 1 ;;
        *) return 0 ;;
    esac
}

logi() {
    "$LOG_BIN" -t nDev "$*" >/dev/null 2>&1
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

uptime_s() {
    { read -r up rest < "${NDEV_UPTIME:-/proc/uptime}"; } 2>/dev/null || return 1
    up=${up%%.*}
    case "$up" in
        ''|*[!0-9]*) return 1 ;;
    esac
    echo "$up"
}

# The trace stays in memory until a USB drive is mounted. It never goes to internal storage.
wifi_flush() {
    [ -n "$trace" ] || return 0
    mount=$(usb_root) || return 1
    if [ -z "$folder" ]; then
        # One check per boot, so the boot id keeps the name unique even with an unset clock.
        folder="$mount/nDev-WiFi-$(stamp)-${BOOT_ID%%-*}"
        mkdir "$folder" 2>/dev/null || { folder=""; return 1; }
    fi
    # The drive can be pulled or swapped mid-run. Never follow the old path off the drive.
    [ "${folder%/*}" = "$mount" ] && [ -d "$folder" ] || return 1
    echo "$trace" >> "$folder/wifi.log" || return 1
    trace=""
}

wifi_note() {
    logi "wifi $1"
    read -r elapsed rest < "${NDEV_UPTIME:-/proc/uptime}" || elapsed=unknown
    trace="${trace:+$trace
}$elapsed $1"
    wifi_flush
}

# One plain line for the app about the last check. It never decides anything.
wifi_reason() {
    [ -e "$S" ] || return 0 # Uninstalled meanwhile: leave no new file behind.
    echo "$1" > "$D/wifi.reason" && chmod 644 "$D/wifi.reason"
} 2>/dev/null

# The pause marker is the truth about whether this attempt blocks the next one.
wifi_result() {
    why=$1
    [ ! -e "$D/wifi.pending" ] || why="Paused: $why"
    wifi_reason "$why"
}

# The line with which native/WifiBoot.java ends, in plain words. Other lines are progress.
wifi_outcome() {
    case "$1" in
        "client radio enabled") wifi_result "Wi-Fi was switched on." ;;
        "client radio enabled; could not clear pause")
            wifi_result "Wi-Fi was switched on, but the pause marker could not be removed." ;;
        "already enabled") wifi_result "Wi-Fi was already on." ;;
        "client already starting") wifi_result "Wi-Fi was already starting." ;;
        "cancelled") wifi_result "Cancelled before any change." ;;
        "paused after unconfirmed start"|"pause marker already present")
            wifi_result "An earlier Wi-Fi start was not confirmed." ;;
        "stalled before any change") wifi_result "The unit slept or stalled during the check." ;;
        "boot window passed") wifi_result "Too long after boot to change the radio." ;;
        "unknown radio state") wifi_result "The radio reported an unknown state." ;;
        "conflicting radio state") wifi_result "Wi-Fi and the hotspot were both on." ;;
        "timed out") wifi_result "The radio did not finish switching in time." ;;
        "client stopped") wifi_result "Wi-Fi was stopping or stopped again." ;;
        "radio changed during startup") wifi_result "The radio changed while Wi-Fi was starting." ;;
        "radio changed before request") wifi_result "The radio changed just before the switch." ;;
        "hotspot restarting") wifi_result "The hotspot started again during the switch." ;;
        "hotspot in use or idle state unverified")
            wifi_result "The hotspot was in use, or could not be confirmed idle." ;;
        "unsupported hotspot API"|"no Wi-Fi service")
            wifi_result "This firmware does not offer the needed Wi-Fi control." ;;
        "saved hotspot setting changed") wifi_result "The saved hotspot setting changed during the check." ;;
        "saved hotspot setting unreadable") wifi_result "The saved hotspot setting could not be read." ;;
        "client request rejected") wifi_result "Android refused to switch Wi-Fi on." ;;
        "stopped: "*) wifi_result "The check failed (${1#stopped: })." ;;
        "controller failed") wifi_result "The Wi-Fi check could not run." ;;
    esac
}

# A check that died left "Checking" behind.
wifi_interrupted() {
    case "$(cat "$D/wifi.reason" 2>/dev/null)" in
        Checking*) wifi_result "The last Wi-Fi check was interrupted." ;;
    esac
}

wifi_trace() {
    trace=""
    folder=""
    acted=0
    enabled=0
    why=""
    while IFS= read -r event; do
        case "$event" in
            "request "*) acted=1 ;;
            "client radio enabled"*) enabled=1 ;;
        esac
        wifi_outcome "$event"
        wifi_note "$event"
    done
    [ -n "$why" ] || wifi_result "The Wi-Fi check ended without a result."
    if [ "$enabled" = 1 ]; then
        # Radio on is not a connection. Record whether an address and ADB followed.
        got="none after 20 s"
        n=0
        while [ "$n" -lt 10 ]; do
            case "$(sh "$TOOLS" network 2>/dev/null)" in
                *"Wi-Fi IPv4|none"*) ;;
                *"Wi-Fi IPv4|"*) got=assigned; break ;;
            esac
            sleep 2
            n=$((n + 1))
        done
        wifi_note "client address: $got"
        if [ ! -e "$D/wifi.pending" ]; then
            if [ "$got" = assigned ]; then
                wifi_reason "Wi-Fi was switched on and has an address."
            else
                wifi_reason "Wi-Fi was switched on but got no address within 20 seconds."
            fi
        fi
        if adb_tcp_on_now; then wifi_note "ADB over Wi-Fi: on"; else wifi_note "ADB over Wi-Fi: off"; fi
    elif [ "$acted" = 1 ]; then
        sleep 5 # Let the failure reach the logs saved below.
    fi
    # A short attempt can end before the drive is mounted.
    n=0
    while ! wifi_flush && [ "$n" -lt 30 ]; do
        sleep 2
        n=$((n + 1))
    done
    [ "$acted" = 1 ] && [ -n "$folder" ] && [ -z "$trace" ] || return 0
    mount=$(usb_root) && [ "${folder%/*}" = "$mount" ] && [ -d "$folder" ] || return 0
    # A radio change was requested: keep the system's own account of it, win or lose.
    for b in main system radio events; do
        "$LOGCAT" -d -b "$b" -v threadtime > "$folder/$b.log" 2>&1
    done
    "$DMESG" > "$folder/kernel.log" 2>&1
    "$DUMPSYS" wifi > "$folder/wifi-service.txt" 2>&1
    sync
}

# wifi.run holds the pid of the check that owns it.
wifi_run_alive() {
    pid=""
    { read -r pid < "$D/wifi.run"; } 2>/dev/null
    case "$pid" in
        ''|*[!0-9]*) return 1 ;;
    esac
    [ -d "${NDEV_PROC:-/proc}/$pid" ]
}

# Stopping the service cancels a check that has sent no radio command. wifi.run stays while the
# worker lives: a restart must not settle beside it, nor the app clear a pause it may still need.
wifi_cancel() {
    # "true", not ":": mksh exits the whole script when a redirect on ":" fails.
    if wifi_run_alive; then true > "$D/wifi.stop"; else rm -f "$D/wifi.run"; fi
}

# Stopping the hotspot makes Android save wifi_ap_on=0. Put back the 1 that was there, so later
# boots start the hotspot as stock does. The value is only read at boot: no radio command.
restore_wifi_ap() {
    cur=$("$SETTINGS" get global wifi_ap_on 2>/dev/null) || return 1
    case "$cur" in
        0)
            # The settings tool exits 0 even when the write failed: read it back.
            "$SETTINGS" put global wifi_ap_on 1 >/dev/null 2>&1
            [ "$("$SETTINGS" get global wifi_ap_on 2>/dev/null)" = 1 ] || return 1
            ;;
        1) ;;
        *) return 1 ;; # Unreadable: keep the marker and try again later.
    esac
    rm -f "$AP_MARK"
}

wifi_boot() {
    # A restart must neither show a check that no longer runs nor disown one that still does.
    wifi_run_alive || { rm -f "$D/wifi.run"; wifi_interrupted; }
    [ -n "$BOOT_ID" ] || return
    [ "$(cat "$D/wifi.done" 2>/dev/null)" != "$BOOT_ID" ] || return
    # First start of this boot: a check marker is from an earlier boot, whatever has its pid now.
    rm -f "$D/wifi.run"
    echo "$BOOT_ID" > "$D/wifi.done" || return
    [ "$("$GETPROP" sys.boot_completed 2>/dev/null)" = 1 ] ||
        { wifi_result "Android did not finish starting in time."; return; }
    [ "$(setting wifi)" = 1 ] || { rm -f "$D/wifi.reason"; return; }
    # Only a choice saved during an earlier boot counts: switching it on never touches the radio now.
    armed=$(cat "$D/wifi.armed" 2>/dev/null)
    [ -n "$armed" ] && [ "$armed" != "$BOOT_ID" ] ||
        { logi "wifi waits for the next boot"; wifi_result "Waiting for the next restart."; return; }
    if [ -e "$D/wifi.pending" ]; then
        logi "wifi paused after unconfirmed start"
        # Keep why that start failed when it is known.
        case "$(cat "$D/wifi.reason" 2>/dev/null)" in
            Paused:*) ;;
            *) wifi_result "An earlier Wi-Fi start was not confirmed." ;;
        esac
        return
    fi
    up=$(uptime_s) && [ "$up" -lt "$WIFI_WINDOW" ] ||
        { logi "wifi boot window passed"; wifi_result "Too long after boot to change the radio."; return; }
    rm -f "$D/wifi.stop" # A stop request only concerns the check that was running then.
    echo "$$" > "$D/wifi.run" || return
    wifi_reason "Checking Wi-Fi startup."
    (
        {
            echo "boot check"
            # Only go ahead when the saved hotspot value can be read, so it can be put back.
            ap_prev=$("$SETTINGS" get global wifi_ap_on 2>/dev/null)
            case "$ap_prev" in
                1) true > "$AP_MARK" || { echo "hotspot marker not saved"; ap_prev=""; } ;;
                0) ;;
                *)
                    # A failed read prints "null" like a value that was never set, plus an error
                    # line. Read again with that line kept: only a clean null counts.
                    ap_prev=$("$SETTINGS" get global wifi_ap_on 2>&1)
                    [ "$ap_prev" = null ] || { echo "hotspot read: $ap_prev"; ap_prev=""; }
                    ;;
            esac
            if [ -z "$ap_prev" ]; then
                echo "saved hotspot setting unreadable"
            else
                CLASSPATH="$APP_DIR/bin/wifi-boot.jar" "${NDEV_APP_PROCESS:-/system/bin/app_process}" \
                    /system/bin WifiBoot "$D" "$WIFI_WINDOW" 2>&1 || echo "controller failed"
            fi
            if [ "$ap_prev" = 1 ]; then
                if restore_wifi_ap; then echo "saved hotspot setting: on"; else echo "saved hotspot setting: not restored"; fi
            fi
            # The service records this worker's pid right after starting it: let that land first.
            n=0
            while [ "$n" -lt 3 ] && [ "$(cat "$D/wifi.run" 2>/dev/null)" = "$$" ]; do
                sleep 1
                n=$((n + 1))
            done
            rm -f "$D/wifi.run"
        } | wifi_trace
    ) &
    # Written here, by the process that also settles and stops, so neither can race the worker.
    echo "$!" > "$D/wifi.run"
}

# Leftovers of a check that was killed: clear its marker and put the saved hotspot value back.
wifi_settle() {
    [ -e "$D/wifi.run" ] || [ -e "$AP_MARK" ] || return 0
    wifi_run_alive && return 0
    rm -f "$D/wifi.run"
    wifi_interrupted
    [ -e "$AP_MARK" ] && [ -z "$ap_tried" ] || return 0
    restore_wifi_ap || ap_tried=1 # Once per service start: each try starts a program.
}

apply_adb_usb() {
    if [ "$1" = 1 ]; then
        if ! adb_usb_on_now && [ ! -e "$ADB_USB_MARK" ]; then
            : > "$ADB_USB_MARK"
        fi
        "$N" adb usb-on >/dev/null 2>&1
    else
        if [ -e "$ADB_USB_MARK" ]; then
            "$N" adb usb-off >/dev/null 2>&1
            rm -f "$ADB_USB_MARK"
        fi
    fi
}

apply_adb_tcp() {
    if [ "$1" = 1 ]; then
        if ! adb_tcp_on_now && [ ! -e "$ADB_TCP_MARK" ]; then
            : > "$ADB_TCP_MARK"
        fi
        "$N" adb tcp-on >/dev/null 2>&1
    else
        if [ -e "$ADB_TCP_MARK" ]; then
            "$N" adb tcp-off >/dev/null 2>&1
            rm -f "$ADB_TCP_MARK"
        fi
    fi
}

set_logcat_size() {
    # Some units' logcat has no -G; ignore the failure and keep the setting storeable.
    for b in main system radio events crash; do
        /system/bin/logcat -b "$b" -G "$1" >/dev/null 2>&1 || true
    done
    return 0
}

apply_logcat() {
    if [ "$1" = 1 ]; then
        set_logcat_size 16M
        : > "$LOGCAT_MARK"
    else
        set_logcat_size 256K
        rm -f "$LOGCAT_MARK"
    fi
}

apply_stay_awake() {
    if [ "$1" = 1 ]; then
        if [ ! -e "$STAY_MARK" ]; then
            prev=$("$SETTINGS" get global stay_on_while_plugged_in 2>/dev/null)
            case "$prev" in
                *[!0-9]*) prev="" ;;
            esac
            echo "$prev" > "$STAY_MARK" 2>/dev/null
            chmod 644 "$STAY_MARK" 2>/dev/null
        fi
        "$SVC" power stayon true >/dev/null 2>&1 || true
    else
        if [ -e "$STAY_MARK" ]; then
            prev=$(cat "$STAY_MARK" 2>/dev/null)
            case "$prev" in
                *[!0-9]*) prev="" ;;
            esac
            if [ -n "$prev" ]; then
                "$SETTINGS" put global stay_on_while_plugged_in "$prev" >/dev/null 2>&1 || true
            else
                "$SVC" power stayon false >/dev/null 2>&1 || true
            fi
            rm -f "$STAY_MARK"
        fi
    fi
}

# The file a log goes on in: path without .log. A file that is already large is left alone,
# because FAT32 ends a file at 4 GB.
log_part() {
    part=$1.log
    n=1
    while [ -e "$part" ] && [ "$(size_kb "$part")" -ge 1000000 ]; do
        n=$((n + 1))
        part=$1-$n.log
    done
    echo "$part"
}

kernel_stream() {
    KMSG=${NDEV_KMSG:-/dev/kmsg}
    kmsg_pid=""
    klog=$(log_part "$1/kernel")
    echo "=== kernel $(date) ===" >> "$klog"
    "$DMESG" >> "$klog" 2>>"$1/09-errors.log"
    if [ -r "$KMSG" ]; then
        echo "=== kernel stream $(date) ===" >> "$klog"
        # By path: the unit's shell has its own cat, which would run as "sh" and survive stop_stream.
        "$CAT" "$KMSG" >> "$klog" 2>>"$1/09-errors.log" &
        kmsg_pid=$!
    fi
}

# Starts one log of a recording: folder, log name.
start_log() {
    if [ "$2" = kernel ]; then
        kernel_stream "$1"
        return
    fi
    fmt=threadtime
    [ "$2" != events ] || fmt=time
    "$LOGCAT" -b "$2" -v "$fmt" >> "$(log_part "$1/$2")" 2>>"$1/09-errors.log" &
    case "$2" in
        main) main_pid=$! ;;
        system) sys_pid=$! ;;
        radio) radio_pid=$! ;;
        events) events_pid=$! ;;
        crash) crash_pid=$! ;;
    esac
}

save_pids() {
    echo "$STREAM_ID $main_pid $sys_pid $radio_pid $events_pid $crash_pid $kmsg_pid" > "$SP"
    chmod 644 "$SP" 2>/dev/null
}

# Starts logs again that ended while others go on, at most every 30 passes: recording folder.
# False while an Android log stays down. The kernel log does not count: each try saves a dmesg.
watch_streams() {
    [ "$retry_in" -le 0 ] || retry_in=$((retry_in - 1))
    ended=""
    lost=0
    for s in "main:$main_pid" "system:$sys_pid" "radio:$radio_pid" "events:$events_pid" \
        "crash:$crash_pid" "kernel:$kmsg_pid"; do
        p=${s#*:}
        [ "$p" != - ] || continue
        [ -z "$p" ] || [ ! -d "/proc/$p" ] || continue
        s=${s%%:*}
        ended="$ended $s"
        [ "$s" = kernel ] || lost=1
    done
    [ -n "$ended" ] || return 0
    [ "$retry_in" -eq 0 ] || return "$lost"
    retry_in=30
    echo "$(date): log ended, starting it again:$ended" >> "$1/09-errors.log"
    for s in $ended; do start_log "$1" "$s"; done
    save_pids
}

# Every input device that has a mute key; the steering wheel reports KEY_K.
hotkey_devices() {
    dev=""
    "$GETEVENT" -pl 2>/dev/null | while IFS= read -r line; do
        case "$line" in
            "add device "*) dev=${line#*: } ;;
            *" KEY_MUTE"*|*" KEY_K "*)
                [ -z "$dev" ] || echo "$dev"
                dev=""
                ;;
        esac
    done
}

# One device. getevent holds its output back until it exits, so it is asked for one event at a time.
hotkey_device() {
    down=""
    while true; do
        line=$("$GETEVENT" -l -c 1 "$1" 2>/dev/null) || { sleep 5; continue; }
        case "$line" in # The unit pads the last word with spaces.
            *" KEY_MUTE "*" DOWN"*|*" KEY_K "*" DOWN"*) down=$(uptime_s) ;;
            *" KEY_MUTE "*" UP"*|*" KEY_K "*" UP"*)
                [ -n "$down" ] && now=$(uptime_s) || continue
                held=$((now - down))
                down=""
                if [ "$held" -ge "$SHOT_HOLD" ] && [ "$(setting mute_shot)" = 1 ]; then
                    logi "mute screenshot requested"
                    sh "$TOOLS" screenshot >/dev/null 2>&1
                fi
                ;;
        esac
    done
}

hotkey_watch() {
    [ -x "$GETEVENT" ] || return 0
    rm -f "$D/hotkey.events" # A pipe that versions before 1.1.0 left behind.
    pids=""
    trap 'for p in $pids; do kill "$p" 2>/dev/null; done; exit 0' TERM INT
    for dev in $(hotkey_devices); do
        hotkey_device "$dev" &
        pids="$pids $!"
    done
    wait
}

hotkey_start() {
    case "$hotkey_pid" in
        ''|*[!0-9]*) ;;
        *) [ -d "/proc/$hotkey_pid" ] && return 0 ;;
    esac
    hotkey_watch &
    hotkey_pid=$!
}

hotkey_stop() {
    case "$hotkey_pid" in
        ''|*[!0-9]*) ;;
        *) kill "$hotkey_pid" 2>/dev/null ;;
    esac
    hotkey_pid=""
}

stop_stream() {
    if [ -r "$SP" ]; then
        b=""; p1=""; p2=""; p3=""; p4=""; p5=""; p6=""
        { read -r b p1 p2 p3 p4 p5 p6; } < "$SP"
        if [ "$b" = "$STREAM_ID" ]; then
            for p in $p1 $p2 $p3 $p4 $p5 $p6; do
                case "$p" in
                    ''|*[!0-9]*) continue ;;
                esac
                comm=$(cat "/proc/$p/comm" 2>/dev/null)
                case "$comm" in
                    logcat|cat|dmesg) kill "$p" 2>/dev/null ;;
                esac
            done
        fi
        rm -f "$SP"
    fi
    rm -f "$SB"
    for p in $main_pid $sys_pid $radio_pid $events_pid $crash_pid $kmsg_pid; do
        case "$p" in
            ''|*[!0-9]*) continue ;;
        esac
        comm=$(cat "/proc/$p/comm" 2>/dev/null)
        case "$comm" in
            logcat|cat|dmesg) kill "$p" 2>/dev/null ;;
        esac
    done
    main_pid=""
    sys_pid=""
    radio_pid=""
    events_pid=""
    crash_pid=""
    kmsg_pid=""
}

stream_alive() {
    [ -r "$SP" ] || return 1
    b=""; p1=""; p2=""; p3=""; p4=""; p5=""; p6=""
    { read -r b p1 p2 p3 p4 p5 p6; } < "$SP"
    [ "$b" = "$STREAM_ID" ] || return 1
    for p in $p1 $p2 $p3 $p4 $p5 $p6; do
        case "$p" in
            ''|*[!0-9]*) continue ;;
        esac
        if [ -d "/proc/$p" ]; then
            return 0
        fi
    done
    return 1
}

start_stream() {
    root=$1
    stamp=$(stamp)
    dir="$root/NEMESIS-logs-$stamp"
    n=1
    until mkdir "$dir" 2>/dev/null; do
        dir="$root/NEMESIS-logs-$stamp-$n"
        n=$((n + 1))
        if [ "$n" -gt 500 ]; then
            return 1
        fi
    done

    echo "$dir" > "$SD"
    chmod 644 "$SD" 2>/dev/null
    crash_ok=0
    if [ -e /dev/log/crash ]; then
        crash_ok=1
    fi
    {
        echo "nDev log capture"
        echo "================"
        echo "started: $(date)"
        echo "USB folder: $dir"
        echo "Logs are written continuously. Unplugging can lose recent output."
        echo "Nothing is written to internal storage except nDev's own state."
        echo
        echo "main.log    main logcat buffer"
        echo "system.log  system logcat buffer"
        echo "radio.log   radio logcat buffer"
        echo "events.log  events buffer"
        if [ "$crash_ok" = 1 ]; then
            echo "crash.log   crash buffer"
        fi
        echo "kernel.log  dmesg snapshot, then /dev/kmsg while readable"
        echo
        echo "A log that ends early is started again and noted in 09-errors.log. It can then repeat"
        echo "some lines, and after about 1 GB it goes on in a new file, such as main-2.log."
    } > "$dir/00-README.txt"
    echo "nDev log capture started $(date)" > "$dir/00-started.txt"
    echo "run as: $(id)" >> "$dir/00-started.txt"

    crash_pid="-"
    for s in main system radio events; do start_log "$dir" "$s"; done
    [ "$crash_ok" = 0 ] || start_log "$dir" crash
    start_log "$dir" kernel
    save_pids
    # Uptime, not the date: the clock can jump by years when the unit sets it after boot.
    uptime_s > "$SB"
    sync
    return 0
}

# True when the folder or the recording time has reached its limit. A limit that cannot be
# measured does not stop the recording; the free-space floor still applies.
record_capped() {
    cap=$(setting_value record_cap_mb)
    case "$cap" in
        256|1024|2048) [ "$(size_kb "$1")" -lt $((cap * 1024)) ] || return 0 ;;
    esac
    cap=$(setting_value record_cap_min)
    case "$cap" in
        15|60) ;;
        *) return 1 ;;
    esac
    begun=$(cat "$SB" 2>/dev/null)
    [ -n "$begun" ] && up=$(uptime_s) && [ $((up - begun)) -ge $((cap * 60)) ]
}

# One pass of the recorder; $1 is record_logs.
record_step() {
    if [ "$1" != 1 ]; then
        if stream_alive; then
            stop_stream
            sync # The app says the drive may be unplugged once this reads off.
        fi
        [ ! -e "$SD" ] || rm -f "$SD"
        set_state off
        return
    fi
    # A reached limit holds, through service restarts too, until recording is switched off.
    [ "$(cat "$ST" 2>/dev/null)" != state=capped ] || return 0
    root=$(usb_root)
    if stream_alive; then
        if [ -z "$root" ]; then
            stop_stream
            set_state waiting
        elif is_low_space "$root"; then
            stop_stream
            set_state low_space
        elif [ ! -d "$(cat "$SD" 2>/dev/null)" ]; then
            # The folder or its marker is gone, or the drive was swapped: the next pass starts a new one.
            stop_stream
            set_state waiting
        elif record_capped "$(cat "$SD" 2>/dev/null)"; then
            stop_stream
            sync
            set_state capped
        elif watch_streams "$(cat "$SD" 2>/dev/null)"; then
            set_state recording
        else
            set_state partial
        fi
    elif [ -z "$root" ]; then
        set_state waiting
    elif is_low_space "$root"; then
        set_state low_space
    elif start_stream "$root"; then
        set_state recording
    else
        set_state waiting
    fi
}

restore_all() {
    hotkey_stop
    stop_stream
    rm -f "$D/wifi.run" # Cancels a waiting check before the slow steps below.
    [ ! -e "$AP_MARK" ] || restore_wifi_ap
    rm -f "$D/wifi.armed"
    # The hotspot marker goes only when the value is back: an update can still retry it.
    for f in wifi.stop wifi.pending wifi.done wifi.reason service.alive; do rm -f "$D/$f"; done
    # An update keeps the settings, ADB, logcat size and keep-awake for the new version's service.
    [ "${1:-}" != update ] || return 0
    if [ -e "$ADB_USB_MARK" ]; then
        "$N" adb usb-off >/dev/null 2>&1
        rm -f "$ADB_USB_MARK"
    fi
    if [ -e "$ADB_TCP_MARK" ]; then
        "$N" adb tcp-off >/dev/null 2>&1
        rm -f "$ADB_TCP_MARK"
    fi
    if [ -e "$LOGCAT_MARK" ]; then
        set_logcat_size 256K
        rm -f "$LOGCAT_MARK"
    fi
    if [ -e "$STAY_MARK" ]; then
        apply_stay_awake 0
    fi
    rm -f "$S" "$ST" "$SD" "$SP" "$ADB_USB_MARK" "$ADB_TCP_MARK" "$LOGCAT_MARK" "$OPEN_MARK" "$STAY_MARK"
    # wifi.reason again: a check that was just cancelled may have written it since.
    for f in .status.lp .pkglist last_shot wifi.reason; do rm -f "$D/$f"; done
    for f in "$D"/.log.*; do [ ! -e "$f" ] || rm -f "$f"; done # Left by a log read that was cut off.
    rmdir "$D" 2>/dev/null
}

case "$1" in
    stop)
        wifi_cancel
        hotkey_stop
        stop_stream
        set_state off
        exit 0
        ;;
    restore)
        restore_all "${2:-}"
        exit 0
        ;;
esac

trap 'wifi_cancel; hotkey_stop; stop_stream; rm -f "$D/service.alive"; exit 0' TERM INT

mkdir -p "$D" 2>/dev/null
mark_alive
stop_stream
[ "$(cat "$ST" 2>/dev/null)" = state=capped ] || set_state off

# Wait for Android, but do not hang forever if a unit never sets the property.
tries=0
while [ "$("$GETPROP" sys.boot_completed 2>/dev/null)" != "1" ] && [ "$tries" -lt 90 ]; do
    sleep 2
    tries=$((tries + 1))
done

hotkey_start
wifi_boot
last_usb=""
last_tcp=""
last_big="0"
last_stay=""

# Launch Developer once after the unit boots when enabled. The marker keeps a service
# restart in the same boot from opening it again; a setting changed later applies next boot.
boot=$BOOT_ID
open_due=0
if [ -n "$boot" ]; then
    done_boot=$(cat "$OPEN_MARK" 2>/dev/null)
    if [ "$(setting open_on_boot)" = 1 ]; then
        [ "$done_boot" = "$boot" ] || open_due=1
    elif [ "$done_boot" != "$boot" ]; then
        echo "$boot" > "$OPEN_MARK" 2>/dev/null
        chmod 644 "$OPEN_MARK" 2>/dev/null
    fi
fi
open_tries=0
open_wait=0

while true; do
    adb_usb=$(setting adb_usb)
    adb_tcp=$(setting adb_tcp)
    logcat_big=$(setting logcat_big)
    stay_awake=$(setting stay_awake)
    record_logs=$(setting record_logs)

    if [ "$adb_usb" != "$last_usb" ]; then
        apply_adb_usb "$adb_usb"
        last_usb=$adb_usb
    fi
    if [ "$adb_tcp" != "$last_tcp" ]; then
        apply_adb_tcp "$adb_tcp"
        last_tcp=$adb_tcp
    fi
    if [ "$logcat_big" != "$last_big" ]; then
        apply_logcat "$logcat_big"
        last_big=$logcat_big
    fi
    if [ "$stay_awake" != "$last_stay" ]; then
        apply_stay_awake "$stay_awake"
        last_stay=$stay_awake
    fi
    wifi_settle

    record_step "$record_logs"

    if [ "$open_due" = 1 ]; then
        if [ "$(setting open_on_boot)" != 1 ]; then
            open_due=0
        elif [ "$open_wait" -gt 0 ]; then
            open_wait=$((open_wait - 1))
        elif [ "$open_tries" -ge 12 ]; then
            open_due=0
        else
            launch_ok=0
            if out=$("$AM" start -n com.nemesis.ndev/.MainActivity 2>&1); then
                case "$out" in
                    *Error*) ;;
                    *) launch_ok=1 ;;
                esac
            fi
            if [ "$launch_ok" = 1 ]; then
                echo "$boot" > "$OPEN_MARK" 2>/dev/null
                chmod 644 "$OPEN_MARK" 2>/dev/null
                open_due=0
            else
                open_tries=$((open_tries + 1))
                open_wait=5
            fi
        fi
    fi

    sleep 1
done
