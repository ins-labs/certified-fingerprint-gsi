# certified-fingerprint-gsi

A Magisk boot script that makes a phone running a Generic System Image report the build fingerprint of a Google-certified Pixel 9a, so the Play Store stops treating it as an uncertified device.

## What it does

Android decides what kind of device it is from a set of system properties. On a GSI those properties describe a generic build: the fingerprint says `aosp_arm64`, the build is signed with `test-keys`, and Google Play answers "Device is not certified". Apps that check the profile, and the Play Store's own catalogue, then behave as they would on an unknown device.

This script runs at every boot from Magisk's `service.d`, and rewrites seventeen properties with Magisk's `resetprop` so the phone reports the profile of a real Pixel 9a running the December 2025 Android 16 QPR2 release build.

Nothing is written to the system partition. The properties live in memory only, and they are re-applied at each boot. Delete the script and reboot, and the phone is back to its own GSI identity.

## The device profile it reports

| Property | Value |
| --- | --- |
| `ro.build.fingerprint` | `google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys` |
| `ro.build.description` | `tegu-user 16 BP4A.251205.006 14401865 release-keys` |
| `ro.build.id` | `BP4A.251205.006` |
| `ro.build.version.incremental` | `14401865` |
| `ro.build.display.id` | `BP4A.251205.006` |
| `ro.build.flavor` | `tegu-user` |
| `ro.build.product` | `tegu` |
| `ro.build.version.security_patch` | `2025-12-05` |
| `ro.build.tags` | `release-keys` |
| `ro.build.type` | `user` |
| `ro.product.brand` | `google` |
| `ro.product.name` | `tegu` |
| `ro.product.device` | `tegu` |
| `ro.product.model` | `Pixel 9a` |
| `ro.product.manufacturer` | `Google` |
| `ro.product.first_api_level` | `35` |
| `ro.board.first_api_level` | `35` |

That is: Pixel 9a (codename `tegu`), Android 16, build `BP4A.251205.006`, build number `14401865`, December 2025 security patch, release-keys, build type `user`.

Where the values come from:

- Google's factory image page, <https://developers.google.com/android/images>: Pixel 9a, Android 16.0.0, build `BP4A.251205.006` (December 2025), codename `tegu`.
- Google's Android 16 QPR2 GSI release page, <https://developer.android.com/topic/generic-system-image/releases>: build `BP4A.251205.006`, build number `14401865`, security patch December 2025, validated by Google on the Pixel 9a.

## Requirements

- Magisk installed and working (the script calls `resetprop`, which ships with Magisk).
- A root shell to place the file. `adb` or a terminal app with `su` both work.

## Install

```sh
# from a computer with adb
adb push pixel9a-fingerprint-7c48ea64.sh /sdcard/
adb shell su -c 'mkdir -p /data/adb/service.d && cp /sdcard/pixel9a-fingerprint-7c48ea64.sh /data/adb/service.d/ && chmod 755 /data/adb/service.d/pixel9a-fingerprint-7c48ea64.sh && ls -l /data/adb/service.d/'
```

Or copy the file to `/data/adb/service.d/` by hand and make it executable (`chmod 755`). Then reboot. Magisk runs every executable file in `service.d` at `late_start service`.

## Verify

After the reboot:

```sh
adb shell getprop ro.build.fingerprint
# google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys

adb shell getprop ro.product.model
# Pixel 9a

adb shell getprop ro.build.id
# BP4A.251205.006

adb shell su -c 'cat /data/adb/pixel9a-fingerprint.log'
# 2026-12-15 18:02:11 OK fingerprint=google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys props=17ok/0fail verified=yes
```

The script writes one line per boot to `/data/adb/pixel9a-fingerprint.log`, readable by root only. `verified=yes` means the fingerprint and model read back correctly after being set; `verified=no` prints the values the phone actually has. A second line appears if `resetprop` refused any property.

`getprop` proves what the property store holds. It does not prove what apps see: see "When it runs" below.

In Play Store, clear the app's storage (or use Play Store's own settings) and reopen it, then check Play Store > Settings > About > Play Protect certification. It can take a while, and a Play Services restart helps.

## Remove

```sh
adb shell su -c 'rm /data/adb/service.d/pixel9a-fingerprint-7c48ea64.sh'
adb shell su -c 'rm -f /data/adb/pixel9a-fingerprint.log'
```

Then reboot. The next boot comes up with the GSI's own properties, because none of the values were ever written to disk or to the system partition.

## When it runs, and what that means

`service.d` scripts run at Magisk's `late_start service`, which is after zygote has already started. Zygote reads the build properties into `android.os.Build` before that point, so:

- Code that reads system properties directly (`getprop`, most native code, many shell and system checks) sees the new values.
- Code that reads `android.os.Build.FINGERPRINT`, `Build.MODEL` and friends from the already-running Java runtime may still see the GSI's original values, because those fields were fixed when zygote started.
- Google Play Services may therefore see a split identity: property reads new, `Build.*` old. Whether that is enough for Play to treat the device as a certified Pixel 9a has to be checked on the device, not from the log.

An app that displays `Build.FINGERPRINT` is the honest check. If Play still reports the GSI identity, the usual next step is to run the same property changes earlier (Magisk `post-fs-data.d`, which runs before zygote and briefly blocks boot) or to use a Zygisk-based build-property hook instead.

This script is also not compatible with another fingerprint module doing the same job (for example Play Integrity Fix): two modules writing the same properties means the result depends on which ran last. Use one or the other.

## The post-fs-data variant

`pixel9a-fingerprint-post-fs-data-7c48ea64.sh` sets the same seventeen properties to the same values, and is installed in `/data/adb/post-fs-data.d/` instead of `service.d`. It is a separate file, not a replacement, and the `service.d` script above is unchanged.

Why it exists: `post-fs-data` runs before zygote starts, so the properties are already in place when zygote copies them into `android.os.Build`. That is the one thing the `late_start` variant cannot do. If the goal is for Play Store to see the new identity through `Build.*`, this is the variant that can achieve it.

What it costs: Magisk runs `post-fs-data` scripts synchronously and waits for them, so anything that hangs or crashes there delays or blocks boot. That is the whole trade, and it is why the variant is written the way it is:

- No `set -e` and no `set -u`, so no failed command and no unset variable can abort it.
- A watchdog is armed before anything else runs and `SIGKILL`s the script after ten seconds, so even a hang it did not anticipate cannot hold boot past that. Magisk's own limit is 35 seconds for `post-fs-data` scripts inside a 40-second blocking stage.
- There is no unbounded path at all. Every `resetprop` call runs under `timeout -s KILL 3`, and if the device has no `timeout` that accepts those flags the script logs that and stops instead of running an unbounded command on the boot path.
- No `sleep` in the property path and no unbounded loop: one pass of writes, one read-back, at most one re-apply of a value that did not stick. The only sleep is the watchdog's own, and it is bounded.
- The two `first_api_level` properties are written as a pair and put back if either one does not take, so a half-changed pair never reaches vold or keystore.
- Normal return paths end in `exit 0`: resetprop missing, no usable `timeout`, not root, log unwritable, everything. The one path that does not is the watchdog, which kills the script outright after ten seconds.
- Nothing is persisted, so recovery is always "disable the file and reboot".

Install:

```sh
adb push pixel9a-fingerprint-post-fs-data-7c48ea64.sh /sdcard/
adb shell su -c 'mkdir -p /data/adb/post-fs-data.d && cp /sdcard/pixel9a-fingerprint-post-fs-data-7c48ea64.sh /data/adb/post-fs-data.d/ && chmod 755 /data/adb/post-fs-data.d/pixel9a-fingerprint-post-fs-data-7c48ea64.sh && ls -l /data/adb/post-fs-data.d/'
```

Then reboot. Its log is `/data/adb/pixel9a-fingerprint-post-fs-data.log`: a `START` line and then an `OK`, `FAILED` or `SKIPPED` line, all carrying the kernel's boot id and the stage marker, so it cannot be mistaken for the `service.d` variant's log and a run that was cut short cannot be read as the previous boot's success. A run that ends in a rejected property also writes a third line naming them. The not-root path writes only the `SKIPPED` line.

Install one variant or the other, never both: they write the same properties and the later one wins.

To disable it, `chmod -x` the file, move it out of `/data/adb/post-fs-data.d/`, or delete it, then reboot. A rename is not enough: Magisk runs every executable regular file in that directory whatever it is called, so `mv x.sh x.sh.off` keeps running it.

If a boot loop starts after installing this file: boot Magisk's safe mode (hold Volume Down while booting) or boot to recovery, `chmod -x` or delete `/data/adb/post-fs-data.d/pixel9a-fingerprint-post-fs-data-7c48ea64.sh`, and reboot. The `service.d` variant is the safe fallback, because it cannot affect boot.

One extra risk the `service.d` variant does not carry: `ro.product.first_api_level` and `ro.board.first_api_level` are read by vold and keystore during early boot, and this variant changes them before those readers run. That is the reason the guards above exist, and the reason to try the `service.d` variant first if a boot problem would be expensive for you.

## Risks, in plain words

- **It re-identifies the phone to every app.** Any app that reads the fingerprint, model, brand or build now sees a Pixel 9a on a Google release build. Some apps behave differently depending on what device they think they are on: some unlock features, some change their layout, some refuse to run on devices they do not recognise.
- **Play may offer or hide apps based on a Pixel profile.** The catalogue you see is filtered by the reported device. You may gain apps that are Pixel-only, and you may lose apps that are tied to your real hardware.
- **Certification is still a server-side decision keyed to the GSF ID.** Google Play decides certification from the Google Services Framework ID that talks to its servers, not from the phone alone. Changing the fingerprint can make a device certifiable, but the device still has to be registered: the usual route is the ID shown by Play Store under Settings > About, registered at <https://www.google.com/android/uncertified>. This script registers nothing.
- **Play Integrity and banking checks still fail.** They do not trust properties. They ask a hardware-backed key inside the phone to attest to the boot state, and a rooted phone with an unlocked bootloader fails that attestation whatever the fingerprint says. Google Wallet, most banking apps, and some games will keep refusing to run or keep hiding features. Nothing in this script changes that.
- **The phone stays rooted.** Rooting alone is enough for many apps to refuse to run, and that is not something a property change fixes.
- **Nothing is written to the system partition.** The properties are runtime-only and disappear at the next boot without the script. The only installed files are the chosen script in `/data/adb/service.d/` or `/data/adb/post-fs-data.d/`, and its log in `/data/adb/`.
- **It can go stale.** Build IDs and fingerprints are tied to a release. The profile reported here is a December 2025 build, so it ages. If the phone's real vendor and system partitions are much newer or older than the reported profile, some checks may notice the mismatch. Update the values when the profile you want to report changes.
- **Only part of the identity changes.** The system, vendor and boot image fingerprints (`ro.system.build.fingerprint`, `ro.vendor.build.fingerprint`, `ro.bootimage.build.fingerprint`) and the per-partition product properties still describe the GSI and the real hardware. They are deliberately left alone: rewriting vendor and odm properties on a GSI can break vendor services. A Pixel fingerprint sitting next to another vendor's fingerprint is detectable by anything that compares them.

## Licence

GPL-3.0. See [LICENSE](LICENSE). The comparable Magisk fingerprint fixes use the same licence.
