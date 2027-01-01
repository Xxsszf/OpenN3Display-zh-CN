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
    [ ! -e "$RUN_DIR/n3_user_mute" ] &&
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
        (( dt >= 0 && dt < limit_us )) || exit 8
    }
    wait_until() {
        goal=$1
        elapsed
        delta=$(( $1 - dt ))
        if (( delta > 300 )); then
            (( delta < 2600000 )) || exit 9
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
            5) set -- 0 262 465 500 500 330 225 750 750 392 225 1000 1000 440 465 1500 1500 392 465 2000 2000 349 225 2250 2250 330 225 2500 2500 294 465 3000 3000 349 465 3500 3500 330 465 4000 4000 440 225 4250 4250 392 225 4500 4500 330 465 5000 5000 294 465 5500 5500 392 465 6000 6000 349 465 6500 6500 294 465 7000 7000 262 465 7500 7500 262 400 8000 ;;
            6) set -- 0 220 385 420 420 262 189 630 630 330 189 840 840 349 385 1260 1260 392 189 1470 1470 440 385 1890 1890 330 189 2100 2100 294 385 2520 2520 262 385 2940 2940 330 385 3360 3360 392 189 3570 3570 349 189 3780 3780 330 189 3990 3990 294 189 4200 4200 247 385 4620 4620 330 385 5040 5040 440 385 5460 5460 523 189 5670 5670 494 189 5880 5880 392 385 6300 6300 349 189 6510 6510 330 189 6720 6720 294 385 7140 7140 262 385 7560 7560 220 385 7980 7980 262 385 8400 8400 330 385 8820 8820 247 385 9240 9240 220 385 9660 9660 220 320 10080 ;;
            7) set -- 0 659 234 260 260 587 234 520 520 494 485 1040 1040 440 234 1300 1300 587 234 1560 1560 523 485 2080 2080 392 234 2340 2340 440 234 2600 2600 494 485 3120 3120 587 234 3380 3380 659 234 3640 3640 784 485 4160 4160 698 485 4680 4680 659 234 4940 4940 523 234 5200 5200 440 485 5720 5720 392 485 6240 6240 494 234 6500 6500 587 234 6760 6760 659 485 7280 7280 523 485 7800 7800 494 234 8060 8060 440 234 8320 8320 392 485 8840 8840 392 420 9360 ;;
            8) set -- 0 294 585 620 620 349 279 930 930 440 279 1240 1240 523 585 1860 1860 466 585 2480 2480 392 585 3100 3100 440 279 3410 3410 349 279 3720 3720 330 585 4340 4340 392 585 4960 4960 587 585 5580 5580 523 585 6200 6200 440 279 6510 6510 392 279 6820 6820 349 585 7440 7440 330 279 7750 7750 349 279 8060 8060 392 585 8680 8680 349 585 9300 9300 294 520 9920 ;;
            9) set -- 0 330 221 245 245 494 455 735 735 659 455 1225 1225 587 221 1470 1470 494 455 1960 1960 392 455 2450 2450 523 455 2940 2940 659 221 3185 3185 784 221 3430 3430 659 455 3920 3920 587 221 4165 4165 698 455 4655 4655 659 221 4900 4900 523 455 5390 5390 587 455 5880 5880 494 455 6370 6370 392 221 6615 6615 370 221 6860 6860 330 455 7350 7350 330 390 7840 ;;
            10) set -- 0 349 315 350 350 440 315 700 700 587 665 1400 1400 523 315 1750 1750 440 315 2100 2100 392 665 2800 2800 466 315 3150 3150 440 315 3500 3500 349 665 4200 4200 294 315 4550 4550 349 315 4900 4900 392 665 5600 5600 466 665 6300 6300 440 315 6650 6650 587 315 7000 7000 698 665 7700 7700 659 665 8400 8400 587 665 9100 9100 523 315 9450 9450 440 315 9800 9800 392 665 10500 10500 349 315 10850 10850 330 315 11200 11200 294 665 11900 11900 294 600 12600 ;;
            11) set -- 0 554 768 792 792 622 769 1585 1585 415 504 2113 2113 622 768 2905 2905 698 768 3697 3697 831 119 3829 3829 740 119 3961 3961 698 119 4093 4093 554 119 4225 4225 554 769 5018 5018 622 768 5810 5810 415 504 6338 6338 415 1296 7658 7658 415 119 7790 7790 415 120 7923 7923 466 119 8055 8055 554 119 8187 8187 466 119 8319 8319 554 119 8451 8451 554 768 9243 9243 622 768 10035 10035 415 504 10563 10563 622 769 11356 11356 698 768 12148 12148 831 119 12280 12280 740 119 12412 12412 698 119 12544 12544 554 119 12676 12676 554 768 13468 13468 622 769 14261 14261 415 504 14789 14789 415 1296 16109 16109 554 119 16241 16241 554 119 16637 16637 554 119 16769 16769 554 119 17430 17430 466 240 17694 17694 523 240 17958 17958 554 240 18222 18222 554 240 18486 18486 622 240 18750 18750 523 372 19146 19146 466 119 19278 19278 415 1297 21391 21391 466 240 21655 21655 466 240 21919 21919 523 240 22183 22183 554 240 22447 22447 466 240 22975 22975 415 240 23239 23239 831 241 23768 23768 831 240 24032 24032 622 1296 25616 25616 466 240 25880 25880 466 240 26144 26144 523 240 26408 26408 554 241 26673 26673 466 240 26937 26937 554 240 27201 27201 622 240 27729 27729 523 240 27993 27993 466 240 28257 28257 466 119 28389 28389 415 1164 29842 29842 466 240 30106 30106 466 240 30370 30370 523 240 30634 30634 554 240 30898 30898 466 240 31162 31162 415 504 31690 31690 622 240 31954 31954 622 240 32218 32218 622 240 32482 32482 698 240 32746 32746 622 1033 33803 33803 554 1296 35123 35123 622 240 35387 35387 698 240 35651 35651 554 240 35915 35915 622 241 36180 36180 622 240 36444 36444 622 240 36708 36708 698 240 36972 36972 622 240 37236 37236 415 240 37500 37500 415 1032 39085 39085 466 240 39349 39349 523 240 39613 39613 554 240 39877 39877 466 240 40405 40405 622 240 40669 40669 698 240 40933 40933 622 240 41725 41725 415 119 41857 41857 466 119 41989 41989 554 119 42121 42121 466 120 42254 42254 698 372 42650 42650 698 372 43046 43046 622 768 43838 43838 415 119 43970 43970 466 119 44102 44102 554 119 44234 44234 466 119 44366 44366 622 372 44762 44762 622 372 45158 45158 554 119 45290 45290 523 120 45423 45423 466 504 45951 45951 415 119 46083 46083 466 119 46215 46215 554 119 46347 46347 466 119 46479 46479 554 504 47007 47007 622 240 47271 47271 523 240 47535 47535 466 240 47799 47799 415 240 48327 48327 415 241 48592 48592 622 504 49120 49120 554 504 50176 50176 415 119 50308 50308 466 119 50440 50440 554 119 50572 50572 466 119 50704 50704 698 372 51100 51100 698 372 51496 51496 622 769 52289 52289 415 119 52421 52421 466 119 52553 52553 554 119 52685 52685 466 119 52817 52817 831 504 53345 53345 523 240 53609 53609 554 119 53741 53741 523 119 53873 53873 466 504 54401 54401 415 119 54533 54533 466 119 54665 54665 554 120 54798 54798 466 119 54930 54930 554 504 55458 55458 622 240 55722 55722 523 240 55986 55986 466 240 56250 56250 415 240 56778 56778 415 240 57042 57042 622 240 57306 57306 554 240 57570 57570 554 1033 59419 59419 554 240 59683 59683 554 240 59947 59947 466 240 60211 60211 554 240 60475 60475 622 240 61532 61532 523 240 61796 61796 466 240 62060 62060 466 119 62192 62192 415 1164 63644 63644 466 240 63908 63908 466 241 64173 64173 523 240 64437 64437 554 240 64701 64701 466 240 64965 64965 415 504 65757 65757 831 240 66021 66021 831 240 66285 66285 622 504 66813 66813 698 240 67077 67077 622 241 67342 67342 554 240 67870 67870 554 240 68134 68134 554 240 68398 68398 466 240 68662 68662 554 240 68926 68926 466 240 69190 69190 554 240 69454 69454 622 240 69982 69982 523 240 70246 70246 466 241 70511 70511 466 119 70643 70643 415 1164 72095 72095 466 240 72359 72359 466 240 72623 72623 523 240 72887 72887 554 240 73151 73151 466 240 73415 73415 415 505 74208 74208 622 240 74472 74472 698 240 74736 74736 622 119 74868 74868 698 372 75264 75264 622 768 76056 76056 554 1297 77377 77377 622 240 77641 77641 698 240 77905 77905 622 504 78433 78433 622 240 78697 78697 622 240 78961 78961 698 240 79225 79225 622 240 79489 79489 415 241 79754 79754 415 1032 81074 81074 415 240 81338 81338 466 240 81602 81602 523 240 81866 81866 554 240 82130 82130 466 240 82658 82658 622 241 82923 82923 698 240 83187 83187 622 240 83979 83979 415 119 84111 84111 466 119 84243 84243 554 119 84375 84375 466 119 84507 84507 698 372 84903 84903 698 372 85299 85299 622 769 86092 86092 415 119 86224 86224 466 119 86356 86356 554 119 86488 86488 466 119 86620 86620 622 372 87016 87016 622 372 87412 87412 554 119 87544 87544 523 119 87676 87676 466 504 88204 88204 415 119 88336 88336 466 119 88468 88468 554 119 88600 88600 466 119 88732 88732 554 505 89261 89261 622 240 89525 89525 523 240 89789 89789 466 240 90053 90053 415 240 90581 90581 415 240 90845 90845 622 504 91373 91373 554 504 92430 92430 415 119 92562 92562 466 119 92694 92694 554 119 92826 92826 466 119 92958 92958 698 372 93354 93354 698 372 93750 93750 622 768 94542 94542 415 119 94674 94674 466 119 94806 94806 554 119 94938 94938 466 119 95070 95070 831 505 95599 95599 523 240 95863 95863 554 119 95995 95995 523 119 96127 96127 466 504 96655 96655 415 119 96787 96787 466 119 96919 96919 554 119 97051 97051 466 119 97183 97183 554 504 97711 97711 622 240 97975 97975 523 240 98239 98239 466 241 98504 98504 415 240 99032 99032 415 240 99296 99296 622 240 99560 99560 554 240 99824 99824 554 504 100880 100880 415 119 101012 101012 466 119 101144 101144 554 119 101276 101276 466 119 101408 101408 698 373 101805 101805 698 372 102201 102201 622 768 102993 102993 415 119 103125 103125 466 119 103257 103257 554 119 103389 103389 466 119 103521 103521 622 372 103917 103917 622 372 104313 104313 554 119 104445 104445 523 119 104577 104577 466 505 105106 105106 415 119 105238 105238 466 119 105370 105370 554 119 105502 105502 466 119 105634 105634 554 504 106162 106162 622 240 106426 106426 523 240 106690 106690 466 240 106954 106954 415 240 107482 107482 415 240 107746 107746 622 505 108275 108275 554 504 109331 109331 415 119 109463 109463 466 119 109595 109595 554 119 109727 109727 466 119 109859 109859 698 372 110255 110255 698 372 110651 110651 622 769 111444 111444 415 119 111576 111576 466 119 111708 111708 554 119 111840 111840 466 119 111972 111972 831 504 112500 112500 523 240 112764 112764 554 119 112896 112896 523 119 113028 113028 466 504 113556 113556 415 119 113688 113688 466 119 113820 113820 554 119 113952 113952 466 120 114085 114085 554 504 114613 114613 622 240 114877 114877 523 240 115141 115141 466 240 115405 115405 415 240 115933 115933 415 240 116197 116197 622 240 116461 116461 554 240 116725 116725 554 1033 118310 118310 440 1824 120158 120158 349 119 120290 120290 311 120 120423 120423 554 372 120819 120819 554 372 121215 121215 523 240 122007 122007 208 504 122535 122535 440 1825 124384 124384 349 119 124516 124516 311 119 124648 124648 554 372 125044 125044 554 372 125440 125440 523 240 126232 126232 208 505 127025 127025 415 119 127157 127157 466 119 127289 127289 554 119 127421 127421 415 119 127553 127553 698 240 127817 127817 415 119 127949 127949 466 119 128081 128081 554 119 128213 128213 466 119 128345 128345 698 240 128873 128873 554 372 129269 129269 554 372 129665 129665 523 241 130986 130986 415 119 131118 131118 466 119 131250 131250 554 119 131382 131382 415 119 131514 131514 698 240 131778 131778 415 119 131910 131910 466 119 132042 132042 554 119 132174 132174 466 119 132306 132306 698 240 132835 132835 554 372 133231 133231 554 372 133627 133627 523 240 134419 134419 208 504 135211 135211 554 240 135475 135475 554 240 135739 135739 466 241 136004 136004 554 240 136268 136268 622 240 137324 137324 523 240 137588 137588 466 240 137852 137852 466 119 137984 137984 415 1165 139437 139437 466 240 139701 139701 466 240 139965 139965 523 240 140229 140229 554 240 140493 140493 466 240 140757 140757 415 504 141549 141549 831 240 141813 141813 831 240 142077 142077 622 505 142606 142606 698 240 142870 142870 622 240 143134 143134 554 240 143662 143662 554 240 143926 143926 554 240 144190 144190 466 240 144454 144454 554 240 144718 144718 466 240 144982 144982 554 240 145246 145246 622 241 145775 145775 523 240 146039 146039 466 240 146303 146303 466 119 146435 146435 415 1164 147887 147887 466 240 148151 148151 466 240 148415 148415 523 241 148680 148680 554 240 148944 148944 466 240 149208 149208 415 504 150000 150000 622 240 150264 150264 698 240 150528 150528 622 119 150660 150660 698 372 151056 151056 622 769 151849 151849 554 1296 153169 153169 622 240 153433 153433 698 240 153697 153697 622 119 153829 153829 554 119 153961 153961 622 240 154225 154225 622 240 154489 154489 622 241 154754 154754 698 240 155018 155018 622 240 155282 155282 415 240 155546 155546 415 1032 156866 156866 415 240 157130 157130 466 240 157394 157394 523 240 157658 157658 554 241 157923 157923 466 240 158451 158451 622 240 158715 158715 698 240 158979 158979 622 240 159771 159771 415 119 159903 159903 466 119 160035 160035 554 119 160167 160167 466 119 160299 160299 698 372 160695 160695 698 373 161092 161092 622 768 161884 161884 415 119 162016 162016 466 119 162148 162148 554 119 162280 162280 466 119 162412 162412 622 372 162808 162808 622 372 163204 163204 554 119 163336 163336 523 119 163468 163468 466 504 163996 163996 415 120 164129 164129 466 119 164261 164261 554 119 164393 164393 466 119 164525 164525 554 504 165053 165053 622 240 165317 165317 523 240 165581 165581 466 240 165845 165845 415 240 166373 166373 415 240 166637 166637 622 504 167165 167165 554 505 168222 168222 415 119 168354 168354 466 119 168486 168486 554 119 168618 168618 466 119 168750 168750 698 372 169146 169146 698 372 169542 169542 622 769 170335 170335 415 119 170467 170467 466 119 170599 170599 554 119 170731 170731 466 119 170863 170863 831 504 171391 171391 523 240 171655 171655 554 119 171787 171787 523 119 171919 171919 466 504 172447 172447 415 119 172579 172579 466 119 172711 172711 554 119 172843 172843 466 119 172975 172975 554 505 173504 173504 622 240 173768 173768 523 240 174032 174032 466 240 174296 174296 415 240 174824 174824 415 240 175088 175088 622 240 175352 175352 554 240 175616 175616 554 504 176673 176673 415 119 176805 176805 466 119 176937 176937 554 119 177069 177069 466 119 177201 177201 698 372 177597 177597 698 372 177993 177993 622 768 178785 178785 415 119 178917 178917 466 119 179049 179049 554 119 179181 179181 466 119 179313 179313 622 373 179710 179710 622 372 180106 180106 554 119 180238 180238 523 119 180370 180370 466 504 180898 180898 415 119 181030 181030 466 119 181162 181162 554 119 181294 181294 466 119 181426 181426 554 504 181954 181954 622 240 182218 182218 523 240 182482 182482 466 240 182746 182746 415 241 183275 183275 415 240 183539 183539 622 504 184067 184067 554 504 185123 185123 415 119 185255 185255 466 119 185387 185387 554 119 185519 185519 466 119 185651 185651 698 373 186048 186048 698 372 186444 186444 622 768 187236 187236 415 119 187368 187368 466 119 187500 187500 554 119 187632 187632 466 119 187764 187764 831 504 188292 188292 523 240 188556 188556 554 119 188688 188688 523 119 188820 188820 466 505 189349 189349 415 119 189481 189481 466 119 189613 189613 554 119 189745 189745 466 119 189877 189877 554 504 190405 190405 622 240 190669 190669 523 240 190933 190933 466 240 191197 191197 415 240 191725 191725 415 240 191989 191989 622 241 192254 192254 554 240 192518 192518 554 504 193574 193574 415 119 193706 193706 466 119 193838 193838 554 119 193970 193970 466 119 194102 194102 698 372 194498 194498 698 372 194894 194894 622 769 195687 195687 415 119 195819 195819 466 119 195951 195951 554 119 196083 196083 466 119 196215 196215 622 372 196611 196611 622 372 197007 197007 554 119 197139 197139 523 119 197271 197271 466 504 197799 197799 415 119 197931 197931 466 119 198063 198063 554 119 198195 198195 466 119 198327 198327 554 505 198856 198856 622 240 199120 199120 523 240 199384 199384 466 240 199648 199648 415 240 200176 200176 415 240 200440 200440 622 504 200968 200968 554 504 202025 202025 415 119 202157 202157 466 119 202289 202289 554 119 202421 202421 466 119 202553 202553 698 372 202949 202949 698 372 203345 203345 622 768 204137 204137 415 119 204269 204269 466 119 204401 204401 554 119 204533 204533 466 119 204665 204665 831 505 205194 205194 523 240 205458 205458 554 119 205590 205590 523 119 205722 205722 466 504 206250 206250 415 119 206382 206382 466 119 206514 206514 554 119 206646 206646 466 119 206778 206778 554 504 207306 207306 622 240 207570 207570 523 241 207835 207835 466 240 208099 208099 415 240 208627 208627 415 240 208891 208891 622 240 209155 209155 554 240 209419 209419 554 1032 211004 ;;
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
    window=17
    [ "$track" != 11 ] || window=214
    limit_us=$(( (window - 1) * 1000000 ))
    # Keep the timer pipe open during playback. Stop the writer shortly
    # after a track switch so rapid selections do not accumulate timers.
    (
        while [ "$window" -gt 0 ] && music_current; do
            sleep 1
            window=$((window - 1))
        done
    ) | (
        (play_once)
        result=$?
        [ -z "${active_file:-}" ] || rm -f "$active_file"
        exit "$result"
    )
    exit "$?"
)
music_seq=0
music_track=0
music_activity=
# Invalidate requests left by an earlier supervisor.
print -r -- "$.0" > "$MUSIC_TOKEN" || :
music_request() {
    local requested=$1 ticket
    if [ "$requested" != 0 ] && [ "$requested" = "$music_track" ] &&
        [ -n "$music_activity" ] && [ -f "$music_activity" ]; then
        log "Music: tapped playing track $requested again, stopping"
        requested=0
    fi

    music_seq=$((music_seq+1))
    ticket="$$.$music_seq"
    print -r -- "$ticket" > "$MUSIC_TOKEN" || return
    music_track=0
    music_activity=
    [ "$requested" != 0 ] && [ ! -e "$RUN_DIR/n3_user_mute" ] || return 0

    music_activity="$RUN_DIR/music.active.$ticket"
    : > "$music_activity" || return
    music_track=$requested
    (
        active_file=$music_activity
        sleep 0.15
        result=0
        music_play "$requested" "$ticket" || result=$?
        rm -f "$active_file"
        echo "Music track=$requested exit=$result"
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
                case "$band" in 0|1|2|3|4|5|6|7|8|9|10|11) music_request "$band" ;; esac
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
