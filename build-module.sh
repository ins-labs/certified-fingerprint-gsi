#!/bin/sh
# =============================================================================
# build-module.sh - build the Magisk module zip for bootstate-locked-verified
#
# Developer tool. It runs on a computer, not on the phone, so unlike the boot
# script it is allowed to stop on the first error.
#
# The module's post-fs-data.sh is bootstate-locked-verified.sh byte for byte:
# the zip is built from this repository, never hand-assembled, so what a
# reviewer read is what gets installed.
# =============================================================================
set -eu

here=$(cd "$(dirname "$0")" && pwd)
script="$here/bootstate-locked-verified.sh"
prop="$here/module/module.prop"
out="$here/bootstate-locked-verified.zip"

meta="$here/module/META-INF"
for f in "$script" "$prop" "$meta/com/google/android/update-binary" "$meta/com/google/android/updater-script"; do
    if [ ! -f "$f" ]; then
        printf 'missing: %s\n' "$f" >&2
        exit 1
    fi
done

# Refuse to ship a module whose boot script does not even parse.
if ! sh -n "$script"; then
    printf 'syntax error in %s\n' "$script" >&2
    exit 1
fi

stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT INT TERM
cp "$prop" "$stage/module.prop"
cp "$script" "$stage/post-fs-data.sh"
chmod 755 "$stage/post-fs-data.sh"

# META-INF is what makes the same zip flashable in a custom recovery as well as
# installable in the Magisk app: update-binary is Magisk's own module_installer.sh
# (copied verbatim from topjohnwu/Magisk scripts/module_installer.sh) and
# updater-script contains the single line "#MAGISK", exactly as the Magisk
# developer guide prescribes.
cp -R "$meta" "$stage/META-INF"
chmod 755 "$stage/META-INF/com/google/android/update-binary"

rm -f "$out"
( cd "$stage" && zip -X -qr "$out" module.prop post-fs-data.sh META-INF )

printf '%s\n' "$out"
