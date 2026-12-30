#!/system/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# n3_menu_supervisor.sh — Supervises native Settings > Analog menu trigger
# and bridges Settings > Analog > Launch Analog <-> Sparrow2 Analog FPV.
#
# Two-context SELinux-clean architecture (zero extra /vendor files):
#   1. `n3_menu_supervisor.sh helper` runs in u:r:dji_services:s0 and ONLY stops/starts
#      `LD_PRELOAD=/vendor/mod_n3_menu.so /system/bin/dji_glasses -g -f` on request.
#   2. `n3_menu_supervisor.sh` (default) runs in u:r:su:s0, watches `menu_trigger`,
#      runs the launcher with a guarded UI when available, and asks the
#      helper to restart the menu only when the UI is no longer bound.

ANALOG_HOME="/data/dji/analog"
RUN_DIR="/data/local/tmp/odji"
TRIGGER="$RUN_DIR/menu_trigger"
CMD_STOP="$RUN_DIR/glasses_stop"
CMD_START="$RUN_DIR/glasses_start"
NO_MENU="$RUN_DIR/no_menu"
LOG="$RUN_DIR/menu_supervisor.log"
LAUNCH_LOCK="$RUN_DIR/glasses_launch.lock"
# "<boot_id>:<pid>" from a menu start until the UI is back: `stop` from the PC waits for it.
MENU_SESSION="$RUN_DIR/menu_session"
HELPER_LOCK="$RUN_DIR/menu_helper.lock"

mkdir -p "$RUN_DIR" 2>/dev/null

# Epoch seconds with milliseconds in TS. EPOCHREALTIME is a shell builtin (no
# fork); without it the stamp has whole seconds.
now_ts() {
    TS="${EPOCHREALTIME:-}"
    if [ -n "$TS" ]; then TS="${TS%???}"; else TS="$(date +%s 2>/dev/null)"; fi
}

log() {
    now_ts
    echo "[menu-sup] $TS $1" >> "$LOG" 2>/dev/null
}

# dji_glasses must have been bound for GLASSES_SETTLE_SEC before it is stopped
# again: stopping it while it is still bringing up its services and the
# Sparrow2 link was not measured as safe (audit P0-8). GLASSES_UP holds
# "<boot_id> <date +%s>" from the last time the UI was seen to bind.
# /proc/uptime is denied on N3 (see gfsk_pause), so this uses the wall clock;
# a stamp that is missing, unreadable or in the future counts as "just bound"
# and gets the full wait rather than none.
# The stamp is only as old as the first script that looked: on a cold boot the UI
# was up 17 s before that, and the whole settle ran again (2026-12-14, kernel
# log). dji_glasses creates its own uinput devices, so the /dev/input node of
# omc_keys (the last one it adds) dates the instance that is running now.
GLASSES_UP="$RUN_DIR/glasses_bound_at"
GLASSES_SETTLE_SEC=15
now_s() {
    date +%s 2>/dev/null
}
# Seconds since boot: start time (ticks of 10 ms, field 22) of a process forked
# now. Unlike the system-wide uptime file, every context can read its own entry.
boot_age_s() {
    set -- $(cat /proc/self/stat 2>/dev/null)
    [ $# -ge 22 ] || return 0
    shift 21
    case "$1" in ''|*[!0-9]*) return 0 ;; esac
    echo $(($1 / 100))
}
# Epoch second at which the first dji_glasses of this boot had its input devices,
# for a node dated before the boot: N3 sets its clock from the gfsk RTC 0.5-1 s
# after omc_keys is made (6 of 6 kernel logs, 2026-12-13..15), so every cold boot
# looks like that. init's own start time is monotonic; the devices followed it
# after 2.8 s, GLASSES_BRINGUP_SEC leaves some room. Early boot only: later the UI
# may be another instance. The nanoseconds are cut as text (32-bit arithmetic).
GLASSES_BRINGUP_SEC=4
first_glasses_start_s() {
    [ "$2" -lt 60 ] || return 0
    bt="$(getprop ro.boottime.dji_glasses 2>/dev/null)"
    bt="${bt%?????????}"
    case "$bt" in ''|*[!0-9]*) return 0 ;; esac
    up_at=$((bt + 1 + GLASSES_BRINGUP_SEC))
    [ "$up_at" -le "$2" ] && echo $(($1 - $2 + up_at))
    return 0
}
# Epoch second at which the running dji_glasses finished adding its input
# devices, or empty if that cannot be told (UI not bound, sysfs unreadable, or a
# time outside this boot that first_glasses_start_s cannot place). The device
# nodes vanish with the process, so a node that exists while 0x1c00 is bound
# belongs to the live instance; bound without omc_keys means it is still
# starting, which counts as now. Sysfs mtimes are not used: they are set on first
# lookup, not at creation.
glasses_start_s() {
    [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = 1 ] || return 0
    newest=""; seen_any=0; seen_omc=0
    for d in /sys/class/input/event*; do
        nm=""
        read nm 2>/dev/null < "$d/device/name" || continue
        seen_any=1
        case "$nm" in
            omc_keys) seen_omc=1 ;;
            ext_key|ext_touch) ;;
            *) continue ;;
        esac
        mt="$(stat -c %Y "/dev/input/${d##*/}" 2>/dev/null)"
        case "$mt" in ''|*[!0-9]*) return 0 ;; esac
        [ -n "$newest" ] && [ "$newest" -ge "$mt" ] || newest="$mt"
    done
    [ "$seen_any" = 1 ] || return 0
    if [ "$seen_omc" = 0 ]; then
        now_s
        return 0
    fi
    now="$(now_s)"
    up_for="$(boot_age_s)"
    case "$now$up_for" in ''|*[!0-9]*) return 0 ;; esac
    [ -n "$up_for" ] || return 0
    if [ "$newest" -lt $((now - up_for)) ]; then
        first_glasses_start_s "$now" "$up_for"
    elif [ "$now" -ge "$newest" ]; then
        echo "$newest"
    fi
    return 0
}
note_glasses_bound() {
    up="$(glasses_start_s)"
    echo "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null) ${up:-$(now_s)}" > "$GLASSES_UP.tmp" 2>/dev/null &&
        mv -f "$GLASSES_UP.tmp" "$GLASSES_UP" 2>/dev/null
}
# Seconds since the UI came up, or empty if unknown: from its input device when
# that can be read, else from the stamp of this boot.
glasses_bound_age() {
    up="$(glasses_start_s)"
    if [ -n "$up" ]; then
        echo $(($(now_s) - up))
        return 0
    fi
    gb=""; gt=""
    read gb gt 2>/dev/null < "$GLASSES_UP"
    [ -n "$gb" ] && [ "$gb" = "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" ] || return 0
    now="$(now_s)"
    case "$now$gt" in ''|*[!0-9]*) return 0 ;; esac
    [ "$now" -ge "$gt" ] && echo $((now - gt))
}
wait_glasses_settled() {
    [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = 0 ] && return 0
    age="$(glasses_bound_age)"
    if [ -z "$age" ]; then
        note_glasses_bound
        age=0
    fi
    if [ "$age" -lt "$GLASSES_SETTLE_SEC" ]; then
        log "dji_glasses bound ${age}s ago; settling $((GLASSES_SETTLE_SEC - age))s before stopping it"
        sleep $((GLASSES_SETTLE_SEC - age))
    fi
    return 0
}

stop_glasses_clean() {
    wait_glasses_settled
    # Always setprop 0 FIRST so init never races to respawn a second dji_glasses
    setprop dji.glasses_service 0
    i=0
    while [ "$i" -lt 25 ]; do
        [ "$(getprop init.svc.dji_glasses 2>/dev/null)" = "stopped" ] && break
        sleep 0.2
        i=$((i + 1))
    done
    # Graceful SIGTERM first so VOP/display pipeline shuts down cleanly
    pkill -x dji_glasses 2>/dev/null || killall dji_glasses 2>/dev/null || true
    i=0
    while [ "$i" -lt 15 ]; do
        [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = "0" ] && return 0
        sleep 0.2
        i=$((i + 1))
    done
    # Escalate to SIGKILL only if still alive after 3s
    pkill -9 -x dji_glasses 2>/dev/null || killall -9 dji_glasses 2>/dev/null || true
    sleep 0.5
}

# DJI's player service can freeze while it lets go of a dji_glasses that was just stopped: it waits for
# its own lock, and DJI's album plays nothing until a restart (1 of 15 stops, goggles, 2026-12-27).
# Restart it while the UI is down. Never under the Analog picture (disp.pid). Same in n3_analog_launcher.sh.
media_player_refresh() {
    [ "$(getprop ro.product.device)" = e3t_zv300 ] || return 0
    [ "$(getprop init.svc.dji_media_player)" = running ] || return 0
    [ "$(grep -c 0x1c00 /proc/net/unix)" = 0 ] && [ ! -f "$RUN_DIR/disp.pid" ] || return 0
    setprop dji.media_player 0
    tries=0
    while [ "$(getprop init.svc.dji_media_player)" != stopped ] && [ "$tries" -lt 20 ]; do
        sleep 0.1
        tries=$((tries + 1))
    done
    setprop dji.media_player 1
    tries=0
    while [ "$(getprop init.svc.dji_media_player)" != running ] && [ "$tries" -lt 20 ]; do
        sleep 0.1
        tries=$((tries + 1))
    done
    return 0
}

launch_glasses_with_menu() {
    MENU_PRELOADED=0
    if [ -f "$NO_MENU" ] || [ ! -f /vendor/mod_n3_menu.so ]; then
        media_player_refresh
        setprop dji.glasses_service 1
        return
    fi
    stop_glasses_clean
    media_player_refresh
    ctx="$(cat /proc/self/attr/current 2>/dev/null || true)"
    case "$ctx" in
        *start_dji_system*|*dji_services*)
            LD_PRELOAD=/vendor/mod_n3_menu.so /system/bin/dji_glasses -g -f >/data/dji/glasses_menu.log 2>&1 &
            MENU_PRELOADED=1
            ;;
        *)
            if [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = "0" ]; then
                setprop dji.glasses_service 1
            fi
            ;;
    esac
}

# Create FILE holding "<boot_id> <stamp>" exactly once (O_EXCL via noclobber).
# A command sent through the USB helper can execute twice; without this,
# two dji_glasses were started within 1 ms on 2026-12-13.
claim_once() {
    (set -C; echo "$2" > "$1") 2>/dev/null
}

# A launcher `stop` has the radio. It asks this loop to stop and start the UI, so a Start
# pressed meanwhile waits here, not in the launcher. An old lock is a stop that died.
stop_running() {
    [ -e "$RUN_DIR/start.lock/stop" ] || return 1
    [ $(( $(date +%s) - $(stat -c %Y "$RUN_DIR/start.lock" 2>/dev/null || echo 0) )) -lt 90 ]
}

# Sparrow2 must not be reset under a live dji_glasses, whoever asked for the UI.
wait_radio_reset() {
    i=0
    while [ -d "$RUN_DIR/rf-switch.lock" ] &&
          [ "$(cat "$RUN_DIR/rf-switch.lock/boot_id" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" ]; do
        [ "$i" != 0 ] || log "Radio reset in progress; dji_glasses waits for it"
        if [ "$i" -ge 600 ]; then
            log "Radio switch still running after 120 s; not starting dji_glasses"
            return 1
        fi
        sleep 0.2
        i=$((i + 1))
    done
    return 0
}

launch_glasses_with_menu_once() {
    boot="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    now="$(date +%s 2>/dev/null || echo 0)"
    if ! claim_once "$LAUNCH_LOCK" "$boot $now"; then
        read lb lt < "$LAUNCH_LOCK" 2>/dev/null
        if [ "$lb" = "$boot" ] && [ "$((now - ${lt:-0}))" -lt 20 ] 2>/dev/null; then
            log "dji_glasses launch already in progress; skipping duplicate request"
            return 0
        fi
        rm -f "$LAUNCH_LOCK"
        claim_once "$LAUNCH_LOCK" "$boot $now" || return 0
    fi
    # A refused start must not keep the launch lock: the launcher's own UI start
    # (glasses_up_menu) has no age rule for it and fails while it is there.
    wait_radio_reset || { rm -f "$LAUNCH_LOCK"; return 1; }
    launch_glasses_with_menu
    i=0
    while [ "$i" -lt 50 ] && [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" != 1 ]; do
        sleep 0.2
        i=$((i + 1))
    done
    if [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = 1 ]; then
        note_glasses_bound
    else
        # The UI did not bind: without this the goggles stay with no UI until a
        # reboot. Stop the preloaded instance this call started (never a stock one
        # init is still bringing up), then hand the UI back to init.
        log "Warning: menu UI did not bind 0x1c00 in 10 s; falling back to stock UI"
        if [ "${MENU_PRELOADED:-0}" = 1 ]; then
            pkill -x dji_glasses 2>/dev/null || true
            i=0
            while [ "$i" -lt 15 ] && pgrep -x dji_glasses >/dev/null 2>&1; do
                sleep 0.2
                i=$((i + 1))
            done
            pkill -9 -x dji_glasses 2>/dev/null || true
        fi
        setprop dji.glasses_service 1
    fi
    rm -f "$LAUNCH_LOCK"
}

pid_is_menu_sup() {
    p="$1"
    [ -n "$p" ] && [ "$p" != "$$" ] && kill -0 "$p" 2>/dev/null || return 1
    if [ -r "/proc/$p/cmdline" ]; then
        tr '\0' ' ' < "/proc/$p/cmdline" 2>/dev/null | grep -q 'n3_menu_supervisor' && return 0
        return 1
    fi
    return 0
}

# ---- Role 1: dji_services helper (owns ONLY dji_glasses stop/start) ----
if [ "$1" = "helper" ]; then
    PIDFILE="$RUN_DIR/menu_helper.pid"
    boot="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    if ! claim_once "$HELPER_LOCK" "$boot $$"; then
        read hb hp < "$HELPER_LOCK" 2>/dev/null
        if [ "$hb" = "$boot" ] && pid_is_menu_sup "$hp"; then
            exit 0
        fi
        rm -f "$HELPER_LOCK"
        claim_once "$HELPER_LOCK" "$boot $$" || exit 0
    fi
    sleep 0.2
    read hb hp < "$HELPER_LOCK" 2>/dev/null
    [ "$hp" = "$$" ] || exit 0
    echo "$$" > "$PIDFILE"
    log "Glasses helper online (pid=$$ ctx=$(cat /proc/self/attr/current 2>/dev/null))"
    while true; do
        # The installer removes the pid file to retire helpers it cannot signal.
        if [ "$(cat "$PIDFILE" 2>/dev/null)" != "$$" ]; then
            log "Helper $$ replaced; exiting"
            read hb hp < "$HELPER_LOCK" 2>/dev/null
            [ "$hp" != "$$" ] || rm -f "$HELPER_LOCK"
            exit 0
        fi
        if [ -f "$CMD_STOP" ]; then
            rm -f "$CMD_STOP"
            log "Helper: stopping dji_glasses cleanly..."
            stop_glasses_clean
        elif [ -f "$CMD_START" ]; then
            rm -f "$CMD_START"
            log "Helper: launching dji_glasses with Settings > Analog menu..."
            launch_glasses_with_menu_once
        fi
        sleep 0.25
    done
    exit 0
fi

# ---- Role 2: main supervisor (runs in su, owns Analog launch) ----
PIDFILE="$RUN_DIR/menu_supervisor.pid"
if [ -f "$PIDFILE" ]; then
    old="$(cat "$PIDFILE" 2>/dev/null)"
    if pid_is_menu_sup "$old"; then
        exit 0
    fi
fi
echo "$$" > "$PIDFILE"

log "Supervisor online (pid=$$ ctx=$(cat /proc/self/attr/current 2>/dev/null))"
# Drop service markers, leases and acks left by a session that ended in a reboot.
/system/bin/sh "$ANALOG_HOME/n3_analog_launcher.sh" cleanup-stale >> "$LOG" 2>&1

# DJI's charge-only boot (charger plugged in while off) never starts the UI or
# its services, so there is nothing to attach a menu to.
charge_only_boot() {
    case "$(getprop ro.bootmode 2>/dev/null)" in
        [Cc][Hh][Aa][Rr][Gg][Ee][Rr]*) return 0 ;;
    esac
    return 1
}

# Wait up to 10 s for the stock UI to bind, so the stop below never lands while
# init is still starting it. It is normally up long before we run.
wait_stock_ui() {
    i=0
    while [ "$i" -lt 50 ]; do
        [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = 0 ] || return 0
        sleep 0.2
        i=$((i + 1))
    done
    log "Stock UI not bound after 10 s; attaching the menu anyway"
    return 0
}

# Cold boot (start_dji_system): attach the menu as soon as the stock UI has been
# up for GLASSES_SETTLE_SEC. The settle in stop_glasses_clean is the only fixed
# wait; it used to run after another 4 s sleep and from a late start point.
ctx="$(cat /proc/self/attr/current 2>/dev/null || true)"
case "$ctx" in
    *start_dji_system*)
        if charge_only_boot; then
            log "Charge-only boot: not attaching the Analog menu"
            [ "$(cat "$PIDFILE" 2>/dev/null)" != "$$" ] || rm -f "$PIDFILE"
            exit 0
        fi
        if [ ! -f "$NO_MENU" ] && [ -f /vendor/mod_n3_menu.so ]; then
            wait_stock_ui
            log "Cold-boot attaching Settings > Analog menu (UI up $(glasses_bound_age)s)..."
            launch_glasses_with_menu_once
            log "Cold-boot menu attach done"
        fi
        ;;
esac

# Settings music, independent of the analog renderer.
MUSIC_TOKEN="$RUN_DIR/music.token"
music_current() {
    read -r current < "$MUSIC_TOKEN" && [ "$current" = "$ticket" ] &&
    [ ! -e "$RUN_DIR/analog-on" ] && [ ! -e "$RUN_DIR/disp.pid" ] &&
    [ ! -e "$RUN_DIR/start.lock" ] && [ ! -e "$RUN_DIR/no_music" ] &&
    [ ! -e "$RUN_DIR/dvr.request" ] && [ ! -e "$RUN_DIR/djirec.active" ]
}
music_play() (
    track=$1
    ticket=$2
    music_current || exit 32
    [ "$(getprop ro.product.device)" = e3t_zv300 ] || exit 2
    [ -n "$EPOCHREALTIME" ] || exit 6
    if pidof test_buzzer >/dev/null 2>&1; then exit 5; fi
    bat="$(tail -c 1048576 /blackbox/system/system.log 2>/dev/null | grep cur_vol: | tail -n 1)"
    case "$bat" in *soc_warning:0,*has_soc_low:0,*) ;; *) exit 33 ;; esac
    cap=${bat##*capacity:}
    cap=${cap%%,*}
    case "$cap" in ''|*[!0-9]*) exit 34 ;; esac
    [ "$cap" -ge 30 ] && [ "$cap" -le 100 ] || exit 35
    cd /sys/class/pwm/pwmchip0/pwm1 || exit 7
    for knob in enable period duty_cycle; do [ -w "$knob" ] || exit 36; done
    state() {
        read -r en < enable && read -r per < period && read -r dc < duty_cycle && read -r pol < polarity
    }
    idle() {
        state && [ "$en/$per/$dc/$pol" = "0/$1/0/normal" ]
    }
    elapsed() {
        stamp=$EPOCHREALTIME
        dt=$(( (${stamp%.*} - ${origin%.*}) * 1000000 + 1${stamp#*.} - 1${origin#*.} ))
        (( dt >= 0 && dt < 16000000 )) || exit 8
    }
    wait_until() {
        goal=$1
        elapsed
        delta=$(( $1 - dt ))
        if (( delta > 300 )); then
            (( delta < 550000 )) || exit 9
            while (( delta > 50000 )); do
                music_current || exit 32
                read -r -t 0.040 unused
                [ "$?" = 142 ] || exit 10
                elapsed
                delta=$((goal - dt))
            done
            if (( delta <= 300 )); then return 0; fi
            part=$((1000000+delta))
            read -r -t "0.${part#1}" unused
            rc=$?
            [ "$rc" = 142 ] || exit 10
            elapsed
        fi
        lag=$((dt-$1))
        (( lag <= 50000 && lag > -2000 )) || exit 11
        if (( lag > worst )); then worst=$lag; fi
    }
    restore() {
        trap - EXIT HUP INT TERM
        if [ "$changed" = 1 ] && state; then
            if [ "$per" = "$p" ] && { [ "$dc" = "$d" ] || [ "$dc" = 0 ]; }; then
                if [ "$en" = 1 ]; then print -r -- 0 > enable; fi
                print -r -- 0 > duty_cycle
                print -r -- "$saved" > period
            fi
        fi
        if idle "$saved"; then echo "RESTORED $en $per $dc, count=$count"; else echo "restore not confirmed"; exit 20; fi
    }
    play_once() {
        case "$track" in
            1) set -- 0 440 64 78 78 523 64 156 156 587 138 312 312 587 130 469 469 587 64 547 547 659 64 625 625 698 138 781 781 698 130 938 938 698 64 1016 1016 784 64 1094 1094 659 138 1250 1250 659 129 1406 1406 587 64 1484 1484 523 64 1562 1562 523 70 1641 1641 587 129 1875 1875 440 64 1953 1953 523 64 2031 2031 587 139 2188 2188 587 129 2344 2344 587 64 2422 2422 659 64 2500 2500 698 138 2656 2656 698 129 2812 2812 698 65 2891 2891 784 64 2969 2969 659 138 3125 3125 659 129 3281 3281 587 64 3359 3359 523 65 3438 3438 587 276 3750 3750 440 64 3828 3828 523 64 3906 3906 587 138 4062 4062 587 130 4219 4219 587 64 4297 4297 698 64 4375 4375 784 138 4531 4531 784 130 4688 4688 784 64 4766 4766 880 64 4844 4844 932 138 5000 5000 932 129 5156 5156 880 64 5234 5234 784 64 5312 5312 880 70 5391 5391 587 64 5625 5625 587 64 5703 5703 659 64 5781 5781 698 139 5938 5938 698 129 6094 6094 698 64 6172 6172 784 64 6250 6250 880 69 6328 6328 587 64 6562 6562 587 65 6641 6641 698 64 6719 6719 659 138 6875 6875 659 129 7031 7031 698 64 7109 7109 587 65 7188 7188 659 138 7500 7500 880 64 7578 7578 1047 64 7656 7656 1175 138 7812 7812 1175 130 7969 7969 1175 64 8047 8047 1319 64 8125 8125 1397 138 8281 8281 1397 130 8438 8438 1397 64 8516 8516 1568 64 8594 8594 1319 138 8750 8750 1319 129 8906 8906 1175 64 8984 8984 1047 64 9062 9062 1047 70 9141 9141 1175 129 9375 9375 880 64 9453 9453 1047 64 9531 9531 1175 139 9688 9688 1175 129 9844 9844 1175 64 9922 9922 1319 64 10000 10000 1397 138 10156 10156 1397 129 10312 10312 1397 65 10391 10391 1568 64 10469 10469 1319 138 10625 10625 1319 129 10781 10781 1175 64 10859 10859 1047 65 10938 10938 1175 276 11250 11250 880 64 11328 11328 1047 64 11406 11406 1175 138 11562 11562 1175 130 11719 11719 1175 64 11797 11797 1397 64 11875 11875 1568 138 12031 12031 1568 130 12188 12188 1568 64 12266 12266 1760 64 12344 12344 1865 138 12500 12500 1865 129 12656 12656 1760 64 12734 12734 1568 64 12812 12812 1760 70 12891 12891 1175 64 13125 13125 1175 64 13203 13203 1319 64 13281 13281 1397 139 13438 13438 1397 129 13594 13594 1397 64 13672 13672 1568 64 13750 13750 1760 69 13828 13828 1175 64 14062 14062 1175 65 14141 14141 1397 64 14219 14219 1319 138 14375 14375 1319 129 14531 14531 1175 64 14609 14609 1109 65 14688 14688 1175 138 14844 14844 1175 150 15000 ;;
            2) set -- 0 3520 179 208 208 3520 159 417 417 3520 158 625 625 3520 158 833 833 3136 159 1042 1042 3136 158 1250 1250 2794 179 1458 1458 2794 159 1667 1667 2637 158 1875 1875 2637 158 2083 2083 2349 159 2292 2292 2349 158 2500 2500 1760 179 2708 2708 1760 159 2917 2917 1760 158 3125 3125 1760 158 3333 3333 1760 159 3542 3542 1760 158 3750 3750 2349 359 4167 4167 2349 341 4583 4583 2349 342 5000 5000 2093 359 5417 5417 2093 158 5625 5625 2093 158 5833 5833 2093 342 6250 6250 1397 359 6667 6667 1397 158 6875 6875 1397 158 7083 7083 1397 342 7500 7500 2093 359 7917 7917 2093 158 8125 8125 2093 158 8333 8333 2093 342 8750 8750 1397 359 9167 9167 1397 158 9375 9375 1568 158 9583 9583 1760 342 10000 10000 1760 359 10417 10417 1760 341 10833 10833 1760 342 11250 11250 2349 359 11667 11667 2349 341 12083 12083 2093 342 12500 12500 2349 359 12917 12917 2349 341 13333 13333 1760 342 13750 13750 2349 359 14167 14167 2349 341 14583 14583 2349 405 15000 ;;
            3) set -- 0 587 190 234 234 880 190 469 469 740 190 703 703 988 190 938 938 880 379 1406 1406 659 190 1641 1641 740 190 1875 1875 784 380 2344 2344 587 190 2578 2578 659 190 2812 2812 988 190 3047 3047 880 190 3281 3281 740 380 3750 3750 659 190 3984 3984 988 190 4219 4219 784 190 4453 4453 1175 190 4688 4688 988 379 5156 5156 880 190 5391 5391 784 190 5625 5625 740 190 5859 5859 659 190 6094 6094 587 379 6562 6562 880 380 7031 7031 740 380 7500 7500 587 190 7734 7734 880 190 7969 7969 740 190 8203 8203 988 190 8438 8438 1175 190 8672 8672 1109 190 8906 8906 880 380 9375 9375 784 190 9609 9609 988 190 9844 9844 1175 379 10312 10312 1319 190 10547 10547 1175 190 10781 10781 988 380 11250 11250 880 380 11719 11719 659 190 11953 11953 740 190 12188 12188 784 190 12422 12422 880 190 12656 12656 1109 380 13125 13125 1175 190 13359 13359 880 190 13594 13594 740 379 14062 14062 659 190 14297 14297 740 190 14531 14531 587 380 15000 ;;
            4) set -- 0 659 380 469 469 494 190 703 703 740 190 938 938 784 379 1406 1406 587 380 1875 1875 523 190 2109 2109 659 190 2344 2344 988 379 2812 2812 784 380 3281 3281 659 380 3750 3750 587 380 4219 4219 880 190 4453 4453 784 190 4688 4688 740 190 4922 4922 587 190 5156 5156 494 380 5625 5625 523 380 6094 6094 784 190 6328 6328 659 190 6562 6562 587 380 7031 7031 494 380 7500 7500 659 190 7734 7734 494 190 7969 7969 988 380 8438 8438 880 379 8906 8906 784 190 9141 9141 587 190 9375 9375 523 380 9844 9844 659 190 10078 10078 784 190 10312 10312 1175 380 10781 10781 988 380 11250 11250 880 190 11484 11484 659 190 11719 11719 740 380 12188 12188 784 190 12422 12422 587 190 12656 12656 494 380 13125 13125 523 190 13359 13359 784 190 13594 13594 659 379 14062 14062 587 190 14297 14297 494 190 14531 14531 659 380 15000 ;;
            *) exit 12 ;;
        esac
        music_current || exit 32
        state || exit 30
        saved=$per
        case "$saved" in ''|*[!0-9]*) exit 31 ;; esac
        echo "N3 chime: initial period=$per enable=$en duty=$dc"
        idle "$saved" || { echo "not idle"; exit 13; }
        changed=0
        count=0
        worst=0
        resets=0
        p=$saved
        d=0
        trap 'restore' EXIT
        trap 'exit 14' HUP INT TERM
        origin=$EPOCHREALTIME
        while (( $# >= 4 )); do
            start_us=$(( $1 * 1000 ))
            hz=$2
            end_us=$((start_us + $3 * 1000))
            done_us=$(( $4 * 1000 ))
            shift 4
            wait_until "$start_us"
            if ! music_current; then
                echo "session ended"
                exit 32
            fi
            idle "$p" || { echo "other owner, stop"; changed=0; exit 15; }
            p=$((1000000000 / hz))
            d=$((p / 10))
            # A fresh, disabled channel may not have a period yet. Its first
            # note sets it. Only restore a positive period, never write zero.
            print -r -- "$p" > period || exit 16
            changed=1
            if [ "$saved" = 0 ]; then saved=366300; fi
            print -r -- "$d" > duty_cycle || exit 17
            print -r -- 1 > enable || exit 18
            state && [ "$en/$per/$dc" = "1/$p/$d" ] || exit 19
            if [ "$count" = 0 ]; then echo "N3 chime: first tone $EPOCHREALTIME"; fi
            wait_until "$end_us"
            state || exit 21
            if [ "$en/$per/$dc" != "1/$p/$d" ]; then
                echo "Output changed at $count: $en/$per/$dc expected 1/$p/$d"
                # Only tolerate one silent reset at our own period during UI startup.
                # A new tone or period belongs to another user of the channel.
                [ "$resets" = 0 ] && [ "$per" = "$p" ] && [ "$pol" = normal ] || exit 21
                case "$en/$dc" in 0/0|0/"$d"|1/0) resets=1 ;; *) exit 21 ;; esac
            fi
            if [ "$en" = 1 ]; then print -r -- 0 > enable || exit 22; fi
            if [ "$dc" != 0 ]; then print -r -- 0 > duty_cycle || exit 23; fi
            count=$((count+1))
        done
        wait_until "$done_us"
        echo "PLAYBACK_END notes=$count elapsed_us=$dt max_late_us=$worst"
        exit 0
    }
    sleep 17 | (play_once)
    exit "$?"
)
music_seq=0
music_request() {
    music_seq=$((music_seq+1))
    ticket="$$.$music_seq"
    print -r -- "$ticket" > "$MUSIC_TOKEN" || return
    [ "$1" != 0 ] || return 0
    (
        sleep 0.15
        music_play "$1" "$ticket"
        echo "Music track=$1 exit=$?"
    ) </dev/null >> "$LOG" 2>&1 &
}


# Main trigger watch loop (~0% CPU)
SUP_BOOT_ID="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
while true; do
    # Stamp a UI this boot has not seen bind yet (cold boot, init respawn), so the
    # first Analog start after it settles from a known time.
    sb=""
    read sb _ < "$GLASSES_UP" 2>/dev/null
    if [ "$sb" != "$SUP_BOOT_ID" ] && [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = 1 ]; then
        note_glasses_bound
    fi
    # A newer supervisor (or the installer) owns the pid file: retire, because
    # su cannot signal a start_dji_system supervisor (hidepid=2).
    if [ "$(cat "$PIDFILE" 2>/dev/null)" != "$$" ]; then
        log "Supervisor $$ replaced; exiting"
        exit 0
    fi
    # When running in start_dji_system (cold boot, no separate helper), handle glasses_stop/start directly!
    if [ ! -f "$RUN_DIR/menu_helper.pid" ]; then
        if [ -f "$CMD_STOP" ]; then
            rm -f "$CMD_STOP"
            log "Cold-boot supervisor: stopping dji_glasses cleanly..."
            stop_glasses_clean
        elif [ -f "$CMD_START" ]; then
            rm -f "$CMD_START"
            log "Cold-boot supervisor: launching dji_glasses with Settings > Analog menu..."
            launch_glasses_with_menu_once
        fi
    fi
    if [ -f "$TRIGGER" ] && ! stop_running; then
        line="$(cat "$TRIGGER" 2>/dev/null)"
        rm -f "$TRIGGER"
        set -- $line
        act="$1"; band="${2:-R}"; ch="${3:-5}"; freq="${4:-5806}"
        case "$act" in
            music)
                case "$band" in 0|1|2|3|4) music_request "$band" ;; esac
                continue ;;
            start|synth) music_request 0 ;;
        esac
        if [ "$act" = "start" ] || [ "$act" = "synth" ]; then
            if [ "$act" = "start" ]; then
                log "Menu triggered Analog: $band$ch ($freq MHz)"
            else
                log "Menu triggered Test Color Bars (${band:-6}s)"
            fi
            echo "$SUP_BOOT_ID:$$" > "$MENU_SESSION"
            # The launcher owns both guarded and legacy UI entry.
            if [ "$act" = "start" ]; then
                /system/bin/sh "$ANALOG_HOME/n3_analog_launcher.sh" start-menu "$band" "$ch" "$freq" >> "$LOG" 2>&1
                rc=$?
            else
                /system/bin/sh "$ANALOG_HOME/n3_analog_launcher.sh" synth-menu "${band:-6}" >> "$LOG" 2>&1
                rc=$?
            fi
            if [ "$rc" = 3 ]; then
                log "Another Analog start or session is running; leaving the radio and the UI to it"
                rm -f "$MENU_SESSION"
                continue
            fi
            if [ -f "$RUN_DIR/gfsk.saved" ] || [ -f "$RUN_DIR/media_server.saved" ] ||
               [ -f "$RUN_DIR/sys_perf_log.saved" ] || [ -f "$RUN_DIR/analog-on" ]; then
                /system/bin/sh "$ANALOG_HOME/n3_analog_launcher.sh" recover --no-ui >> "$LOG" 2>&1
            fi
            if [ "$(grep -c 0x1c00 /proc/net/unix)" = 1 ] && [ ! -e "$RUN_DIR/analog-ack" ]; then
                log "Analog session ended with UI still bound"
                rm -f "$MENU_SESSION"
                continue
            fi
            rm -f "$CMD_STOP" "$CMD_START"
            sleep 0.6
            if [ -f "$RUN_DIR/menu_helper.pid" ]; then
                echo 1 > "$CMD_START"
                # Verify helper actually restored 0x1c00 within 5s; fall back to stock UI if helper died
                i=0
                while [ "$i" -lt 25 ]; do
                    [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" != "0" ] && break
                    sleep 0.2
                    i=$((i + 1))
                done
                if [ "$(grep -c 0x1c00 /proc/net/unix 2>/dev/null)" = "0" ]; then
                    if [ -d "$RUN_DIR/rf-switch.lock" ] &&
                       [ "$(cat "$RUN_DIR/rf-switch.lock/boot_id" 2>/dev/null)" = "$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)" ]; then
                        log "Radio switch running; helper starts the UI after it"
                    else
                        log "Warning: menu helper did not restore 0x1c00 in 5s — falling back to stock UI"
                        rm -f "$RUN_DIR/menu_helper.pid" "$CMD_START"
                        setprop dji.glasses_service 1
                    fi
                fi
            else
                launch_glasses_with_menu_once
            fi
            rm -f "$MENU_SESSION"
        fi
    fi
    sleep 0.4
done
