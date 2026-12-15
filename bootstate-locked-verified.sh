#!/system/bin/sh
# =============================================================================
# bootstate-locked-verified.sh - Magisk post-fs-data script
#
# WHAT IT DOES
#   Sets six properties so the phone reports a locked, verified boot state:
#
#     ro.boot.verifiedbootstate=green
#     ro.boot.flash.locked=1
#     ro.boot.veritymode=enforcing
#     ro.debuggable=0
#     ro.secure=1
#     ro.adb.secure=1
#
#   All six are set or none of them are. If any value does not take, the script
#   puts every one of them back to what it was before the run, so the device
#   never ends up reporting half a claim (for example a green verified boot
#   state next to an unlocked flash state, which is itself a tell).
#
# WHAT IT DOES NOT DO
#   It changes what the property store reports. It does not change the
#   bootloader, the AVB state, the dm-verity state, or the verified boot keys.
#   Anything that asks the hardware for attestation - Play Integrity's strong
#   verdicts, key attestation in banking apps, `avbctl`, the bootloader itself -
#   still reports the real state, because that answer does not come from these
#   properties. This is a property-store change, not an unlock, and the README
#   says so in plain words.
#
# INSTALL
#   As a Magisk module (see the README), or copy to /data/adb/post-fs-data.d/
#   and chmod 755. post-fs-data runs before zygote, so these values are in place
#   before any Java process reads them.
#
# DISABLE / UNDO
#   chmod -x the file, move it out of /data/adb/post-fs-data.d/, delete it, or
#   disable the module, then reboot. A rename is not enough: Magisk runs every
#   executable regular file in that directory whatever it is called. Nothing is
#   persisted, so the next boot without it comes up with the real values.
#   Recovery if a boot is blocked: Magisk safe mode (hold Volume Down while
#   booting) or recovery, then chmod -x or delete the file.
#
# LOG
#   A START line and then an OK, FAILED or SKIPPED line in
#   /data/adb/bootstate-locked-verified.log (root only), all carrying the
#   kernel's boot id. SKIPPED means the script decided not to write anything:
#   no resetprop, no usable timeout, or not running as root (that last one logs
#   only the SKIPPED line). A START with no matching result means the run was
#   cut short, so an interrupted boot cannot be read as an earlier success.
#
# BOOT SAFETY
#   1. No `set -e` and no `set -u`: no failing command and no unset variable can
#      abort a post-fs-data script.
#   2. A watchdog is armed before anything else runs and SIGKILLs the script
#      after WATCHDOG_SECONDS, so even an unanticipated hang cannot hold boot
#      past that. Magisk's own limit is 35 seconds for post-fs-data scripts
#      inside a 40-second blocking stage.
#   3. There is no unbounded path at all: every resetprop call runs under
#      `timeout -s KILL`, and if the device has no `timeout` that accepts those
#      flags the script logs that and stops instead of running unbounded work on
#      the boot path.
#   4. No sleep in the property path and no unbounded loop.
#   5. Normal return paths end in `exit 0`. The one that does not is the
#      watchdog, which kills the script outright.
#   6. Nothing is written to a partition, so a bad boot is recoverable by
#      disabling one file or one module.
#
# RISK, IN PLAIN WORDS
#   ro.boot.* values are set by the bootloader and read by vold, keystore and
#   some init services during early boot. Overriding them before those readers
#   run is the point of this script, and it is also the only way it could
#   confuse early boot. If a boot loop starts after installing it, remove it
#   first and read the README section "Boot state: locked and verified".
# =============================================================================

LOG=/data/adb/bootstate-locked-verified.log
# The watchdog is budgeted against every bounded call in the worst case, not
# against one call and not against the happy path:
#   6 writes + 2 property listings + 6 rollback writes = 14 calls
#   14 calls at CALL_TIMEOUT=1 is 14 seconds, plus the getprop reads, which are
#   local and not individually bounded but are covered by the 6-second margin.
# The watchdog sits at 20 seconds, comfortably above that and still far below
# Magisk's 35-second cap for a post-fs-data script. A watchdog that fired
# mid-transaction would kill the script with a half-applied set and no
# rollback, which is the one outcome this script exists to prevent. If a future
# change adds a bounded call, this budget has to grow with it.
CALL_TIMEOUT=1
WATCHDOG_SECONDS=20

# --- logging: never allowed to fail the script -------------------------------
log_line() {
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >>"$LOG" 2>/dev/null
    chmod 600 "$LOG" 2>/dev/null
    return 0
}

# --- bounded execution -------------------------------------------------------
# Every resetprop call runs under a hard per-call timeout. There is deliberately
# no fallback that runs the command unbounded: this is the synchronous boot
# path, so a call that cannot be bounded is a call this script does not make.
TIMEOUT_BIN=''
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
WATCHDOG_PID=''
SELF_PID=$$
SELF_CMDLINE=''
start_watchdog() {
    SELF_CMDLINE="$(tr '\0' ' ' <"/proc/$SELF_PID/cmdline" 2>/dev/null)"
    (
        sleep "$WATCHDOG_SECONDS"
        # Only kill if the process with this pid is still this script. The whole
        # command line is compared, so the check does not depend on the file
        # name: Magisk runs executable files under any name.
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
    if [ "$(id -u 2>/dev/null)" != '0' ]; then
        log_line 'SKIPPED: not running as root'
        return 0
    fi

    read_boot_id
    log_line "START stage=post-fs-data boot=$BOOT_ID pid=$SELF_PID"

    if ! find_timeout; then
        TIMEOUT_BIN=''
        log_line "SKIPPED: no usable timeout binary, refusing to run resetprop unbounded on the boot path boot=$BOOT_ID"
        return 0
    fi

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
        log_line "SKIPPED: resetprop not found, is Magisk running? boot=$BOOT_ID"
        return 0
    fi

    # getprop is required, not optional: every claim this script makes is a
    # read-back, and a snapshot taken through a missing or failing getprop would
    # record every original value as empty. That is how a rollback ends up
    # deleting properties instead of restoring them, so without getprop the
    # script does nothing at all.
    if ! command -v getprop >/dev/null 2>&1; then
        log_line "SKIPPED: getprop not found, nothing can be read back boot=$BOOT_ID"
        return 0
    fi

    # The six values this script reports. Each entry is name:value; the read-back
    # below walks the same list, so a value can never be claimed without being
    # checked.
    PROPS='ro.boot.verifiedbootstate:green
ro.boot.flash.locked:1
ro.boot.veritymode:enforcing
ro.debuggable:0
ro.secure:1
ro.adb.secure:1'

    # restore_prop puts one property back the way it was. Presence is tracked
    # separately from the value, because "was present with an empty value" and
    # "did not exist" are different states that getprop renders identically: the
    # first is restored as an empty value, only the second is deleted.
    restore_prop() {
        if [ "$3" = '1' ]; then
            bounded "$RESETPROP" -n "$1" "$2"
        else
            bounded "$RESETPROP" --delete "$1"
        fi
        return 0
    }

    # Which of the six existed at all before the run, from one listing of the
    # property store. This is the only way to tell absent from empty.
    #
    # The listing must succeed. If it times out or prints nothing, every
    # presence flag would be zero and a rollback would then delete properties
    # that existed before the run, so a failed listing means no writes at all.
    #
    # resetprop prints its listing as [name]: [value], so the pattern has to
    # match the bracketed form; a plain name= pattern never matches and leaves
    # every flag at zero, which is the same failure by another route.
    prop_list="$("$TIMEOUT_BIN" -s KILL "$CALL_TIMEOUT" "$RESETPROP" 2>/dev/null)"
    if [ $? -ne 0 ] || [ -z "$prop_list" ]; then
        log_line "SKIPPED: property listing failed, nothing to compare against boot=$BOOT_ID"
        return 0
    fi
    present_verifiedbootstate=0
    present_flash_locked=0
    present_veritymode=0
    present_debuggable=0
    present_secure=0
    present_adb_secure=0
    case "$prop_list" in *'[ro.boot.verifiedbootstate]:'*) present_verifiedbootstate=1 ;; esac
    case "$prop_list" in *'[ro.boot.flash.locked]:'*) present_flash_locked=1 ;; esac
    case "$prop_list" in *'[ro.boot.veritymode]:'*) present_veritymode=1 ;; esac
    case "$prop_list" in *'[ro.debuggable]:'*) present_debuggable=1 ;; esac
    case "$prop_list" in *'[ro.secure]:'*) present_secure=1 ;; esac
    case "$prop_list" in *'[ro.adb.secure]:'*) present_adb_secure=1 ;; esac

    # Remember the original values before anything is written, so a rollback can
    # put the device back exactly as it was.
    # Every original value is read before the first write, and a read that fails
    # stops the run: a snapshot that silently recorded nothing is what makes a
    # rollback destructive. An empty value that getprop returned successfully is
    # a real value and is kept.
    snapshot_ok=1
    orig_verifiedbootstate="$(getprop ro.boot.verifiedbootstate 2>/dev/null)" || snapshot_ok=0
    orig_flash_locked="$(getprop ro.boot.flash.locked 2>/dev/null)" || snapshot_ok=0
    orig_veritymode="$(getprop ro.boot.veritymode 2>/dev/null)" || snapshot_ok=0
    orig_debuggable="$(getprop ro.debuggable 2>/dev/null)" || snapshot_ok=0
    orig_secure="$(getprop ro.secure 2>/dev/null)" || snapshot_ok=0
    orig_adb_secure="$(getprop ro.adb.secure 2>/dev/null)" || snapshot_ok=0
    if [ "$snapshot_ok" != '1' ]; then
        log_line "SKIPPED: could not read the original values, refusing to change anything boot=$BOOT_ID"
        return 0
    fi

    # put <prop> <value>  -- set one property.
    # The exit status is not treated as the answer: the read-back below is. A
    # resetprop that returns non-zero but leaves the right value in place, or
    # one that returns zero and does not, is caught by reading the value, which
    # is the only thing the result line may report.
    put() {
        bounded "$RESETPROP" -n "$1" "$2"
        return 0
    }

    # get_one <prop> -- read one property back.
    get_one() {
        getprop "$1" 2>/dev/null
    }

    old_ifs="$IFS"
    IFS='
'
    for entry in $PROPS; do
        put "${entry%%:*}" "${entry#*:}"
    done
    IFS="$old_ifs"

    # Read every value back. The claim is only made if all six agree, because a
    # half-applied set is worse than none: "green" next to an unlocked flash
    # state is a contradiction that anything comparing the two will notice.
    mismatched=''
    if [ "$(get_one ro.boot.verifiedbootstate)" != 'green' ]; then
        mismatched="$mismatched ro.boot.verifiedbootstate"
    fi
    if [ "$(get_one ro.boot.flash.locked)" != '1' ]; then
        mismatched="$mismatched ro.boot.flash.locked"
    fi
    if [ "$(get_one ro.boot.veritymode)" != 'enforcing' ]; then
        mismatched="$mismatched ro.boot.veritymode"
    fi
    if [ "$(get_one ro.debuggable)" != '0' ]; then
        mismatched="$mismatched ro.debuggable"
    fi
    if [ "$(get_one ro.secure)" != '1' ]; then
        mismatched="$mismatched ro.secure"
    fi
    if [ "$(get_one ro.adb.secure)" != '1' ]; then
        mismatched="$mismatched ro.adb.secure"
    fi

    boot_state='applied'
    if [ -n "$mismatched" ]; then
        # Put all six back, then read them back again: a rollback that did not
        # take is worse than no rollback, because the rest of the log would read
        # as a clean boot.
        restore_prop ro.boot.verifiedbootstate "$orig_verifiedbootstate" "$present_verifiedbootstate"
        restore_prop ro.boot.flash.locked "$orig_flash_locked" "$present_flash_locked"
        restore_prop ro.boot.veritymode "$orig_veritymode" "$present_veritymode"
        restore_prop ro.debuggable "$orig_debuggable" "$present_debuggable"
        restore_prop ro.secure "$orig_secure" "$present_secure"
        restore_prop ro.adb.secure "$orig_adb_secure" "$present_adb_secure"

        # One listing after the rollback, so a property that should be gone is
        # checked for absence and not only for an empty value.
        after_list="$("$TIMEOUT_BIN" -s KILL "$CALL_TIMEOUT" "$RESETPROP" 2>/dev/null)"
        after_ok=1
        if [ $? -ne 0 ] || [ -z "$after_list" ]; then
            after_ok=0
        fi

        # restored_ok <name> <original value> <was present>
        restored_ok() {
            _now="$(getprop "$1" 2>/dev/null)"
            if [ "$3" = '1' ]; then
                if [ "$_now" = "$2" ]; then
                    return 0
                fi
                return 1
            fi
            if [ "$after_ok" != '1' ]; then
                return 1
            fi
            case "$after_list" in
                *"[$1]:"*) return 1 ;;
            esac
            if [ -z "$_now" ]; then
                return 0
            fi
            return 1
        }

        rollback_bad=''
        restored_ok ro.boot.verifiedbootstate "$orig_verifiedbootstate" "$present_verifiedbootstate" || rollback_bad="$rollback_bad ro.boot.verifiedbootstate"
        restored_ok ro.boot.flash.locked "$orig_flash_locked" "$present_flash_locked" || rollback_bad="$rollback_bad ro.boot.flash.locked"
        restored_ok ro.boot.veritymode "$orig_veritymode" "$present_veritymode" || rollback_bad="$rollback_bad ro.boot.veritymode"
        restored_ok ro.debuggable "$orig_debuggable" "$present_debuggable" || rollback_bad="$rollback_bad ro.debuggable"
        restored_ok ro.secure "$orig_secure" "$present_secure" || rollback_bad="$rollback_bad ro.secure"
        restored_ok ro.adb.secure "$orig_adb_secure" "$present_adb_secure" || rollback_bad="$rollback_bad ro.adb.secure"

        if [ -n "$rollback_bad" ]; then
            boot_state='restore-failed'
            log_line "ABORTED boot state: did not take:$mismatched; rollback DID NOT restore:$rollback_bad boot=$BOOT_ID"
        else
            boot_state='restored'
            log_line "ABORTED boot state: did not take:$mismatched; all six put back and read back boot=$BOOT_ID"
        fi
    fi

    # How many of the six read back correctly. This, not the exit status of the
    # writes, is what the result line reports.
    bad_count=0
    for _m in $mismatched; do
        bad_count=$((bad_count + 1))
    done
    verified_count=$((6 - bad_count))

    if [ "$boot_state" = 'applied' ]; then
        log_line "OK values=${verified_count}/6 verified=yes boot_state=applied stage=post-fs-data boot=$BOOT_ID"
    else
        log_line "FAILED values=${verified_count}/6 verified=no boot_state=$boot_state stage=post-fs-data boot=$BOOT_ID"
    fi

    return 0
}

start_watchdog
main
stop_watchdog

exit 0
