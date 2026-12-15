#!/system/bin/sh
# =============================================================================
# pixel9a-fingerprint-7c48ea64.sh - Magisk late_start service script
#
# WHAT IT DOES
#   Overrides a fixed list of build/product properties at every boot so the
#   phone reports a Google-certified Pixel 9a device profile instead of the
#   LineageOS 23.2 GSI / "test-keys" profile. It exists so the Play Store can
#   stop treating the device as "not certified". Nothing else is touched:
#   no system partition writes, no SELinux changes, no other props removed.
#
# DEVICE PROFILE REPORTED
#   google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys
#   Pixel 9a (codename "tegu"), Android 16 (SDK 36), build BP4A.251205.006,
#   December 2025 (Android 16 QPR2), release-keys, type user.
#   Source of the build ID and codename: Google's factory image page,
#   https://developers.google.com/android/images  ("tegu" for Pixel 9a,
#   16.0.0 (BP4A.251205.006, Dec 2025)). Source of build number 14401865 and
#   the December 2025 security patch: Google's Android 16 QPR2 GSI release
#   page for the same build ID,
#   https://developer.android.com/topic/generic-system-image/releases
#
# INSTALL
#   Copy to /data/adb/service.d/ , chmod 755 , reboot.
#
# DISABLE / UNDO
#   Disable: chmod -x the file, move it out of /data/adb/service.d/, or delete
#   it, then reboot. A rename is not enough: Magisk runs every executable
#   regular file in this directory whatever it is called, so renaming it to
#   .off keeps running it. Reversible: delete the file and reboot - the props
#   are runtime-only and the next boot comes up with the original GSI values
#   again. This file is the only change this script makes to the device.
#
# LOG
#   One line per boot in /data/adb/pixel9a-fingerprint.log (root only).
#
# NOTE ON TIMING
#   late_start service runs after zygote has started, and zygote reads the
#   build properties into android.os.Build before that. Apps that read
#   SystemProperties (getprop) see these values; code paths that read
#   android.os.Build.* may still see the GSI values. See README.
# =============================================================================

LOG=/data/adb/pixel9a-fingerprint.log

TARGET_FINGERPRINT='google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys'
TARGET_DESCRIPTION='tegu-user 16 BP4A.251205.006 14401865 release-keys'
TARGET_BUILD_ID='BP4A.251205.006'
TARGET_MODEL='Pixel 9a'
TARGET_FIRST_API_LEVEL='35'

log_line() {
    # One timestamped line per run; never let a log failure disturb boot.
    printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null)" "$*" >>"$LOG" 2>/dev/null
    chmod 600 "$LOG" 2>/dev/null
    return 0
}

# Magisk's resetprop: prefer PATH, then the usual Magisk locations.
find_resetprop() {
    for candidate in "$(command -v resetprop 2>/dev/null)" \
                     /data/adb/magisk/resetprop \
                     /debug_ramdisk/resetprop \
                     /sbin/resetprop; do
        if [ -n "$candidate" ] && [ -x "$candidate" ]; then
            printf '%s' "$candidate"
            return 0
        fi
    done
    return 1
}

RESETPROP="$(find_resetprop)"
if [ -z "$RESETPROP" ]; then
    log_line 'SKIPPED: resetprop not found, is Magisk running?'
    exit 0
fi

ok_count=0
fail_count=0
failed_props=''

# put <prop> <value>  -- set one property, count success/failure.
put() {
    if "$RESETPROP" -n "$1" "$2" >/dev/null 2>&1; then
        ok_count=$((ok_count + 1))
    else
        fail_count=$((fail_count + 1))
        failed_props="$failed_props $1"
    fi
}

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
put ro.product.first_api_level "$TARGET_FIRST_API_LEVEL"
put ro.board.first_api_level "$TARGET_FIRST_API_LEVEL"

# ro.build.id is the running GSI's own build ID; only rewrite it when it
# differs from the reported device profile's build ID.
current_build_id="$(getprop ro.build.id 2>/dev/null)"
if [ "$current_build_id" = "$TARGET_BUILD_ID" ]; then
    ok_count=$((ok_count + 1))
else
    put ro.build.id "$TARGET_BUILD_ID"
fi

# Read back and re-apply once or twice if something reset the value right
# after it was written. This is a check, not a second set of changes.
attempt=0
while [ "$attempt" -lt 3 ]; do
    got_fingerprint="$(getprop ro.build.fingerprint 2>/dev/null)"
    got_model="$(getprop ro.product.model 2>/dev/null)"
    if [ "$got_fingerprint" = "$TARGET_FINGERPRINT" ] && [ "$got_model" = "$TARGET_MODEL" ]; then
        break
    fi
    attempt=$((attempt + 1))
    "$RESETPROP" -n ro.build.fingerprint "$TARGET_FINGERPRINT" >/dev/null 2>&1
    "$RESETPROP" -n ro.product.model "$TARGET_MODEL" >/dev/null 2>&1
    sleep 1
done

# Read both values once more after the loop, so the log reports what the phone
# actually ended up with and not what the last check saw.
got_fingerprint="$(getprop ro.build.fingerprint 2>/dev/null)"
got_model="$(getprop ro.product.model 2>/dev/null)"

if [ "$got_fingerprint" = "$TARGET_FINGERPRINT" ] && [ "$got_model" = "$TARGET_MODEL" ]; then
    log_line "OK fingerprint=$TARGET_FINGERPRINT props=${ok_count}ok/${fail_count}fail verified=yes"
else
    log_line "FAILED fingerprint=$TARGET_FINGERPRINT props=${ok_count}ok/${fail_count}fail verified=no actual_fingerprint=${got_fingerprint} actual_model=${got_model}"
fi

if [ -n "$failed_props" ]; then
    log_line "FAILED props that resetprop rejected:$failed_props"
fi

exit 0
