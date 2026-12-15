#!/system/bin/sh
# =============================================================================
# pixel9a-fingerprint-post-fs-data-7c48ea64.sh - Magisk post-fs-data script
#
# WHAT IT DOES
#   Same job as pixel9a-fingerprint-7c48ea64.sh: it rewrites a fixed list of
#   build/product properties so the phone reports a Google-certified Pixel 9a
#   profile instead of the GSI / "test-keys" profile. The values are identical
#   to the service.d variant, so the identity reported is the same.
#
# WHY A SECOND FILE
#   service.d runs at late_start service, which is after zygote has started.
#   Zygote copies the build properties into android.os.Build before that, so
#   the service.d variant can leave Play looking at the GSI identity through
#   Build.* even though getprop shows the Pixel values. post-fs-data runs
#   before zygote starts, so the properties are already in place when
#   android.os.Build is initialised and Play actually sees them.
#
#   The price of running that early: Magisk runs post-fs-data scripts
#   synchronously and waits for them, so a script that hangs or crashes here
#   delays or blocks boot. That is why this is a separate file with its own
#   guards, and not a change to the service.d script. Read the BOOT SAFETY
#   section before installing it.
#
# INSTALL
#   Copy to /data/adb/post-fs-data.d/ , chmod 755 , reboot.
#   Install this OR the service.d variant, not both: they write the same
#   properties, and two writers means the last one to run decides.
#
# DISABLE / UNDO
#   chmod -x the file, move it out of /data/adb/post-fs-data.d/, or delete it,
#   then reboot. A rename is not enough: Magisk runs every executable regular
#   file in this directory whatever it is called, so `mv x.sh x.sh.off` keeps
#   running it. The props are runtime-only, so the next boot comes up with the
#   GSI's own values.
#   Recovery if a boot is blocked: Magisk safe mode (hold Volume Down while
#   booting) or recovery, then chmod -x or delete the file.
#
# LOG
#   Two lines per boot in /data/adb/pixel9a-fingerprint-post-fs-data.log
#   (root only), separate from the service.d variant's log so the two cannot
#   be confused: a START line and then an OK or FAILED line, both carrying the
#   kernel's boot id. A START with no matching result means the run was cut
#   short, so an interrupted boot can never be read as the previous boot's
#   success.
#
# BOOT SAFETY (the whole point of this variant)
#   1. No `set -e` and no `set -u`: a failing command must never abort a
#      post-fs-data script, and an unset variable must never do it either.
#   2. Every external call that can wait is bounded, and there is no unbounded
#      path at all: every resetprop call runs under `timeout -s KILL`. If the
#      device has no `timeout` that accepts those flags, the script logs that
#      and does nothing rather than run an unbounded command on the boot path.
#      It never sleeps and never loops on a condition without a fixed counter.
#   3. A watchdog, started before any other work, kills this script with
#      SIGKILL after WATCHDOG_SECONDS, so even a hang this file did not
#      anticipate cannot hold boot past that.
#   4. Every path ends in `exit 0`, including "resetprop is missing", "not
#      root" and "the log could not be written". Magisk only cares about the
#      exit status and the clock: this script can fail to do its job, it
#      cannot fail the boot.
#   5. Nothing is written to a partition and nothing is persisted, so a bad
#      boot is always recoverable by deleting one file.
#
# DEVICE PROFILE REPORTED
#   google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys
#   Pixel 9a (codename "tegu"), Android 16 (SDK 36), build BP4A.251205.006,
#   December 2025 (Android 16 QPR2), release-keys, type user.
#   Sources: Google's factory image page,
#   https://developers.google.com/android/images (Pixel 9a, 16.0.0,
#   BP4A.251205.006, Dec 2025, codename tegu) and the Android 16 QPR2 GSI
#   release page,
#   https://developer.android.com/topic/generic-system-image/releases
#   (build 14401865, December 2025 patch, validated on the Pixel 9a).
#
# NOTE ON TIMING AND RISK
#   Running before zygote is what makes Play see the new identity, and it is
#   also the only reason this file can affect boot. The property writes
#   themselves are cheap. The two properties ro.product.first_api_level and
#   ro.board.first_api_level are read by vold and keystore during early boot,
#   which the service.d variant does not affect; if a boot loop starts after
#   installing this file, delete it first and read the README section
#   "The post-fs-data variant".
# =============================================================================

LOG=/data/adb/pixel9a-fingerprint-post-fs-data.log
WATCHDOG_SECONDS=10
CALL_TIMEOUT=3

TARGET_FINGERPRINT='google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys'
TARGET_DESCRIPTION='tegu-user 16 BP4A.251205.006 14401865 release-keys'
TARGET_BUILD_ID='BP4A.251205.006'
TARGET_MODEL='Pixel 9a'
TARGET_FIRST_API_LEVEL='35'

# --- logging: never allowed to fail the script -------------------------------
log_line() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >>"$LOG" 2>/dev/null
    chmod 600 "$LOG" 2>/dev/null
    return 0
}

# --- bounded execution -------------------------------------------------------
# Every resetprop call runs under a hard per-call timeout (toybox ships
# `timeout`). There is deliberately no fallback that runs the command
# unbounded: this is the synchronous boot path, so a call that cannot be
# bounded is a call this script does not make. find_timeout() is what decides
# that, and it runs inside main() so the watchdog is already armed.
TIMEOUT_BIN=''
# Each candidate is probed before it is accepted, so an executable `timeout`
# that rejects the flags used below does not shadow a later candidate that
# works. Only a candidate that passes the probe is ever returned.
find_timeout() {
    for candidate in /system/bin/timeout /debug_ramdisk/timeout; do
        if [ -x "$candidate" ] && "$candidate" -s KILL 1 true >/dev/null 2>&1; then
            TIMEOUT_BIN="$candidate"
            return 0
        fi
    done
    return 1
}

bounded() {
    "$TIMEOUT_BIN" -s KILL "$CALL_TIMEOUT" "$@" >/dev/null 2>&1
    return $?
}

# --- watchdog ----------------------------------------------------------------
# Whatever happens below, this script is gone after WATCHDOG_SECONDS. The
# subshell's stdio is detached so it cannot hold a pipe open for Magisk, and
# it is killed on the normal exit path. The worst leftover in the normal case
# is one orphaned `sleep` that expires on its own and does nothing.
WATCHDOG_PID=''
SELF_PID=$$
SELF_CMDLINE=''
start_watchdog() {
    # This process's own command line, whatever the script file is called. It
    # is compared whole, so the watchdog does not depend on the file name
    # containing any particular word: Magisk runs executable files in the
    # directory under any name.
    SELF_CMDLINE="$(tr '\0' ' ' <"/proc/$SELF_PID/cmdline" 2>/dev/null)"
    (
        sleep "$WATCHDOG_SECONDS"
        # Only kill if the process with this pid is still this script. If the
        # script has already finished, the pid may belong to something else
        # by now, and that is the one case where killing would be wrong.
        if [ -r "/proc/$SELF_PID/cmdline" ]; then
            now_cmdline="$(tr '\0' ' ' <"/proc/$SELF_PID/cmdline" 2>/dev/null)"
            if [ "$now_cmdline" = "$SELF_CMDLINE" ]; then
                kill -9 "$SELF_PID" 2>/dev/null
            fi
        else
            kill -9 "$SELF_PID" 2>/dev/null
        fi
    ) </dev/null >/dev/null 2>&1 &
    WATCHDOG_PID=$!
    return 0
}

stop_watchdog() {
    if [ -n "$WATCHDOG_PID" ]; then
        kill -9 "$WATCHDOG_PID" 2>/dev/null
    fi
    return 0
}

# --- boot identity -----------------------------------------------------------
# The kernel's boot id changes every boot. Logging it makes an interrupted run
# distinguishable from an earlier boot's success.
BOOT_ID=''
read_boot_id() {
    BOOT_ID="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    if [ -z "$BOOT_ID" ]; then
        BOOT_ID='unknown'
    fi
    return 0
}

# --- main --------------------------------------------------------------------
main() {
    # Magisk runs post-fs-data as root; if that is ever not the case, do nothing.
    if [ "$(id -u 2>/dev/null)" != '0' ]; then
        log_line 'SKIPPED: not running as root'
        return 0
    fi

    read_boot_id
    log_line "START stage=post-fs-data boot=$BOOT_ID pid=$SELF_PID"

    # find_timeout only accepts a `timeout` that passed its own probe. With no
    # usable one the script stops here: an unbounded resetprop on the boot path
    # is exactly what this variant must not do.
    if ! find_timeout; then
        TIMEOUT_BIN=''
        log_line "SKIPPED: no usable timeout binary, refusing to run resetprop unbounded on the boot path boot=$BOOT_ID"
        return 0
    fi

    # Magisk's resetprop: prefer PATH, then the usual Magisk locations.
    RESETPROP=''
    for candidate in "$(command -v resetprop 2>/dev/null)" \
                     /data/adb/magisk/resetprop \
                     /debug_ramdisk/resetprop \
                     /sbin/resetprop; do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            RESETPROP="$candidate"
            break
        fi
    done
    if [ -z "$RESETPROP" ]; then
        log_line 'SKIPPED: resetprop not found, is Magisk running?'
        return 0
    fi

    ok_count=0
    fail_count=0
    failed_props=''

    # put <prop> <value>  -- set one property, count success/failure.
    put() {
        if bounded "$RESETPROP" -n "$1" "$2"; then
            ok_count=$((ok_count + 1))
        else
            fail_count=$((fail_count + 1))
            failed_props="$failed_props $1"
        fi
        return 0
    }

    # ro.product.first_api_level and ro.board.first_api_level are read by vold
    # and keystore during early boot, which is why they are the riskiest two
    # properties this variant sets. Write them as a pair and put both back if
    # either one does not take, so a half-changed pair cannot reach those
    # readers. Reading them back is the only way to know.
    #
    # They are also the first two writes of the run, before the other fifteen
    # properties and before anything that could be slow. The watchdog fires ten
    # seconds after the script starts, so putting the pair first means the only
    # moment a SIGKILL could land between the two writes is the instant between
    # two adjacent resetprop calls, rather than anywhere later in the run.
    #
    # restore_prop puts one property back the way it was, including the case
    # where it was not set at all before this run: then it is deleted again
    # rather than left holding the value this script failed to apply cleanly.
    restore_prop() {
        if [ -n "$2" ]; then
            bounded "$RESETPROP" -n "$1" "$2"
        else
            bounded "$RESETPROP" --delete "$1"
        fi
        return 0
    }

    orig_product_api="$(getprop ro.product.first_api_level 2>/dev/null)"
    orig_board_api="$(getprop ro.board.first_api_level 2>/dev/null)"
    put ro.product.first_api_level "$TARGET_FIRST_API_LEVEL"
    put ro.board.first_api_level "$TARGET_FIRST_API_LEVEL"
    api_pair='applied'
    if [ "$(getprop ro.product.first_api_level 2>/dev/null)" != "$TARGET_FIRST_API_LEVEL" ] ||
       [ "$(getprop ro.board.first_api_level 2>/dev/null)" != "$TARGET_FIRST_API_LEVEL" ]; then
        restore_prop ro.product.first_api_level "$orig_product_api"
        restore_prop ro.board.first_api_level "$orig_board_api"

        # Confirm the rollback actually took. A rollback that did not take is
        # worse than none, because the rest of the log would read as a clean
        # boot, so this is read back like any other write and the result line
        # below refuses to call the boot OK when it did not take.
        now_product_api="$(getprop ro.product.first_api_level 2>/dev/null)"
        now_board_api="$(getprop ro.board.first_api_level 2>/dev/null)"
        if [ "$now_product_api" = "$orig_product_api" ] && [ "$now_board_api" = "$orig_board_api" ]; then
            api_pair='restored'
            log_line "ABORTED first_api_level pair: put back ${orig_product_api:-unset}/${orig_board_api:-unset} and read back, so vold and keystore never see a half-changed pair boot=$BOOT_ID"
        else
            api_pair='restore-failed'
            log_line "ABORTED first_api_level pair: rollback DID NOT take, expected ${orig_product_api:-unset}/${orig_board_api:-unset} got ${now_product_api:-unset}/${now_board_api:-unset} boot=$BOOT_ID"
        fi
    fi

    put ro.build.fingerprint "$TARGET_FINGERPRINT"
    put ro.build.description "$TARGET_DESCRIPTION"
    put ro.build.tags release-keys
    put ro.build.type user
    put ro.build.version.incremental 14401865
    put ro.build.display.id "$TARGET_BUILD_ID"
    put ro.build.flavor tegu-user
    put ro.build.product tegu
    put ro.build.version.security_patch 2025-12-05
    put ro.product.brand google
    put ro.product.name tegu
    put ro.product.device tegu
    put ro.product.model "$TARGET_MODEL"
    put ro.product.manufacturer Google

    # ro.build.id is the running GSI's own build ID; only rewrite it when it
    # differs from the reported device profile's build ID.
    current_build_id="$(getprop ro.build.id 2>/dev/null)"
    if [ "$current_build_id" = "$TARGET_BUILD_ID" ]; then
        ok_count=$((ok_count + 1))
    else
        put ro.build.id "$TARGET_BUILD_ID"
    fi

    # One read-back, one re-apply of anything that did not stick, one final
    # read-back. No sleep and no loop: at post-fs-data every millisecond here
    # is a millisecond of blocked boot.
    got_fingerprint="$(getprop ro.build.fingerprint 2>/dev/null)"
    got_model="$(getprop ro.product.model 2>/dev/null)"
    if [ "$got_fingerprint" != "$TARGET_FINGERPRINT" ]; then
        bounded "$RESETPROP" -n ro.build.fingerprint "$TARGET_FINGERPRINT"
    fi
    if [ "$got_model" != "$TARGET_MODEL" ]; then
        bounded "$RESETPROP" -n ro.product.model "$TARGET_MODEL"
    fi

    got_fingerprint="$(getprop ro.build.fingerprint 2>/dev/null)"
    got_model="$(getprop ro.product.model 2>/dev/null)"

    if [ "$got_fingerprint" = "$TARGET_FINGERPRINT" ] && [ "$got_model" = "$TARGET_MODEL" ] &&
       [ "$api_pair" != 'restore-failed' ]; then
        log_line "OK fingerprint=$TARGET_FINGERPRINT props=${ok_count}ok/${fail_count}fail verified=yes api_pair=$api_pair stage=post-fs-data boot=$BOOT_ID"
    else
        log_line "FAILED fingerprint=$TARGET_FINGERPRINT props=${ok_count}ok/${fail_count}fail verified=no actual_fingerprint=${got_fingerprint} actual_model=${got_model} api_pair=$api_pair stage=post-fs-data boot=$BOOT_ID"
    fi

    if [ -n "$failed_props" ]; then
        log_line "FAILED props that resetprop rejected:$failed_props boot=$BOOT_ID"
    fi

    return 0
}

# The watchdog is armed before anything else runs, so even the timeout probe
# and the log write are inside its window.
start_watchdog
main
stop_watchdog

# Every path ends here with success. Magisk treats a non-zero exit from a
# post-fs-data script as a failure worth reporting, and nothing this script
# does is worth that.
exit 0
