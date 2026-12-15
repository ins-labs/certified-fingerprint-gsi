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

## Boot state: locked and verified

`bootstate-locked-verified.sh` sets the six properties the fingerprint script does not touch, so the phone also reports a locked, verified boot state:

| Property | Value |
| --- | --- |
| `ro.boot.verifiedbootstate` | `green` |
| `ro.boot.flash.locked` | `1` |
| `ro.boot.veritymode` | `enforcing` |
| `ro.debuggable` | `0` |
| `ro.secure` | `1` |
| `ro.adb.secure` | `1` |

It runs at `post-fs-data`, before zygote starts, so the values are in place before any Java process reads them. Install it either way:

- **As a Magisk module:** install `bootstate-locked-verified.zip` in the Magisk app (Modules, then Install from storage), or with `magisk --install-module bootstate-locked-verified.zip`, or flash it in a custom recovery. The zip is built from this repository with `sh build-module.sh`, which copies `bootstate-locked-verified.sh` into the module as `post-fs-data.sh` byte for byte, so what you review is what gets installed. Module metadata is in `module/module.prop`, and `META-INF` carries Magisk's own `module_installer.sh` as `update-binary` plus an `updater-script` containing `#MAGISK`, which is what makes the same zip flashable in recovery.
- **As a plain script:** copy `bootstate-locked-verified.sh` to `/data/adb/post-fs-data.d/` and `chmod 755` it.

**All six or none, with one honest caveat.** The six writes are sequential, because the property service has no atomic multi-property update: a process that samples the store during the few milliseconds of that loop can see a mix of new and original values, and a rollback cannot undo a decision taken from that mix. The all-or-none guarantee is about the state the script leaves behind, not about every instant in between. After writing, the script reads every value back. If any one did not take, it puts all six back to what they were before the run and reads them back again. A half-applied set is worse than none: `verifiedbootstate=green` sitting next to `flash.locked=0` is a contradiction that anything comparing the two will notice, and it is the kind of half-claim that makes a device look tampered with rather than ordinary. The log records which of the three outcomes happened: `boot_state=applied`, `boot_state=restored`, or `boot_state=restore-failed` when even the rollback did not take.

**It is opt-in, and that is the point.** Nothing installs this unless you do, and it exists to make software-only boot-state checks see a locked, verified device. That is spoofing, in plain words: any app that trusts these properties instead of asking the hardware is being fooled by design, and the README of a tool that does that should say so rather than leave it implied.

**What it does not do.** It changes what the property store reports. It does not lock the bootloader, change the AVB state, turn dm-verity back on, or make the device verified. Anything that asks the hardware, including Play Integrity's strong verdicts, key attestation in banking apps, `avbctl`, and the bootloader itself, still gets the real answer, because that answer does not come from these properties. Read that twice before installing: this is a property-store change, not an unlock.

The boot-safety contract it follows:

- no `set -e` and no `set -u`, so no failed command and no unset variable can abort it
- a watchdog armed before anything else, which `SIGKILL`s the script after twenty seconds. That number is budgeted against every bounded call, not one call and not the happy path: six writes, two property listings and six rollback writes at one second each is fourteen seconds worst case, and the watchdog sits above that while staying far below Magisk's 35-second cap. A watchdog that fired mid-transaction would leave a half-applied set with no rollback, which is the one outcome this script exists to prevent
- every `resetprop` call bounded by `timeout -s KILL 1`, with no unbounded fallback: if the device has no usable `timeout`, the script logs that and stops
- no `sleep` in the property path and no unbounded loop
- normal return paths end in `exit 0`, including resetprop missing and not root; the watchdog is the one path that does not
- nothing is persisted, so undo is one file or one module

Log: `/data/adb/bootstate-locked-verified.log`, a `START` line and then an `OK`, `FAILED` or `SKIPPED` line, all carrying the kernel's boot id, plus a line naming any property `resetprop` rejected and, on a rollback, what was put back. `SKIPPED` is a real outcome, not a broken log: it means the script chose to write nothing because there was no `resetprop`, no `getprop`, no usable `timeout`, the property listing failed, an original value could not be read, or it was not running as root. The last one logs only the `SKIPPED` line.

Undo: `chmod -x` the script or delete it, or remove the module, then reboot. A rename is not enough, for the same reason as above.

Extra risk, compared with the fingerprint scripts: `ro.boot.*` values are set by the bootloader and read by vold, keystore and some init services during early boot. This script changes them before those readers run, which is exactly why it can work, and also the reason it is the most invasive script in this repository. If a boot loop starts after installing it, remove it first.

## Risks, in plain words

- **It re-identifies the phone to every app.** Any app that reads the fingerprint, model, brand or build now sees a Pixel 9a on a Google release build. Some apps behave differently depending on what device they think they are on: some unlock features, some change their layout, some refuse to run on devices they do not recognise.
- **Play may offer or hide apps based on a Pixel profile.** The catalogue you see is filtered by the reported device. You may gain apps that are Pixel-only, and you may lose apps that are tied to your real hardware.
- **Certification is still a server-side decision keyed to the GSF ID.** Google Play decides certification from the Google Services Framework ID that talks to its servers, not from the phone alone. Changing the fingerprint can make a device certifiable, but the device still has to be registered: the usual route is the ID shown by Play Store under Settings > About, registered at <https://www.google.com/android/uncertified>. This script registers nothing.
- **Play Integrity and banking checks still fail.** They do not trust properties. They ask a hardware-backed key inside the phone to attest to the boot state, and a rooted phone with an unlocked bootloader fails that attestation whatever the fingerprint says. Google Wallet, most banking apps, and some games will keep refusing to run or keep hiding features. Nothing in this script changes that.
- **The phone stays rooted.** Rooting alone is enough for many apps to refuse to run, and that is not something a property change fixes.
- **Nothing is written to the system partition.** The properties are runtime-only and disappear at the next boot without the script. The only files this creates are the script in `/data/adb/service.d/` and the log in `/data/adb/`.
- **It can go stale.** Build IDs and fingerprints are tied to a release. The profile reported here is a December 2025 build, so it ages. If the phone's real vendor and system partitions are much newer or older than the reported profile, some checks may notice the mismatch. Update the values when the profile you want to report changes.
- **Only part of the identity changes.** The system, vendor and boot image fingerprints (`ro.system.build.fingerprint`, `ro.vendor.build.fingerprint`, `ro.bootimage.build.fingerprint`) and the per-partition product properties still describe the GSI and the real hardware. They are deliberately left alone: rewriting vendor and odm properties on a GSI can break vendor services. A Pixel fingerprint sitting next to another vendor's fingerprint is detectable by anything that compares them.

## Licence

GPL-3.0. See [LICENSE](LICENSE). The comparable Magisk fingerprint fixes use the same licence.
