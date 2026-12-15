# certified-fingerprint-gsi

A Magisk boot script that makes a phone running a Generic System Image report the build fingerprint of a Google-certified Pixel 9a, so the Play Store stops treating it as an uncertified device.

## What it does

Android decides what kind of device it is from a set of system properties. On a GSI those properties describe a generic build: the fingerprint says `aosp_arm64`, the build is signed with `test-keys`, and Google Play answers "Device is not certified". Apps that check the profile, and the Play Store's own catalogue, then behave as they would on an unknown device.

This script runs at every boot from Magisk's `service.d`, and rewrites twelve properties with Magisk's `resetprop` so the phone reports the profile of a real Pixel 9a running the December 2025 Android 16 QPR2 release build.

Nothing is written to the system partition. The properties live in memory only, and they are re-applied at each boot. Delete the script and reboot, and the phone is back to its own GSI identity.

## The device profile it reports

| Property | Value |
| --- | --- |
| `ro.build.fingerprint` | `google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys` |
| `ro.build.description` | `tegu-user 16 BP4A.251205.006 14401865 release-keys` |
| `ro.build.id` | `BP4A.251205.006` |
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

adb shell su -c 'cat /data/local/tmp/fingerprint.log'
# 2026-12-15 18:02:11 OK fingerprint=google/tegu/tegu:16/BP4A.251205.006/14401865:user/release-keys props=12ok/0fail verified=yes
```

The script writes one line per boot to `/data/local/tmp/fingerprint.log`. `verified=yes` means the fingerprint and model read back correctly after being set; `verified=no` prints the value the phone actually has. A second line appears if `resetprop` refused any property.

In Play Store, clear the app's storage (or use Play Store's own settings) and reopen it, then check Play Store > Settings > About > Play Protect certification. It can take a while, and a Play Services restart helps.

## Remove

```sh
adb shell su -c 'rm /data/adb/service.d/pixel9a-fingerprint-7c48ea64.sh'
adb shell su -c 'rm -f /data/local/tmp/fingerprint.log'
```

Then reboot. The next boot comes up with the GSI's own properties, because none of the values were ever written to disk or to the system partition.

## Risks, in plain words

- **It re-identifies the phone to every app.** Any app that reads the fingerprint, model, brand or build now sees a Pixel 9a on a Google release build. Some apps behave differently depending on what device they think they are on: some unlock features, some change their layout, some refuse to run on devices they do not recognise.
- **Play may offer or hide apps based on a Pixel profile.** The catalogue you see is filtered by the reported device. You may gain apps that are Pixel-only, and you may lose apps that are tied to your real hardware.
- **Certification is still a server-side decision keyed to the GSF ID.** Google Play decides certification from the Google Services Framework ID that talks to its servers, not from the phone alone. Changing the fingerprint can make a device certifiable, but the device still has to be registered: the usual route is the ID shown by Play Store under Settings > About, registered at <https://www.google.com/android/uncertified>. This script registers nothing.
- **Play Integrity and banking checks still fail.** They do not trust properties. They ask a hardware-backed key inside the phone to attest to the boot state, and a rooted phone with an unlocked bootloader fails that attestation whatever the fingerprint says. Google Wallet, most banking apps, and some games will keep refusing to run or keep hiding features. Nothing in this script changes that.
- **The phone stays rooted.** Rooting alone is enough for many apps to refuse to run, and that is not something a property change fixes.
- **Nothing is written to the system partition.** The properties are runtime-only and disappear at the next boot without the script. The only files this creates are the script in `/data/adb/service.d/` and the log in `/data/local/tmp/`.
- **It can go stale.** Build IDs and fingerprints are tied to a release. If the phone's real vendor and system partitions are much newer or older than the reported profile, some checks may notice the mismatch. Update the values when the profile you want to report changes.

## Licence

GPL-3.0. See [LICENSE](LICENSE). The comparable Magisk fingerprint fixes use the same licence.
