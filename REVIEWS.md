# Reviews

Two independent AI reviewers went over the script and the README on 2026-12-15, before and after the first commit. Each section names the model or provider, what it said, and what was done about it. The last section is my own call where they disagreed.

Neither reviewer ran the script on a device. Neither did I: nothing in this repository has been executed on a phone.

## Gemini (gemini.google.com, Ins Sherbeeny account)

**Verdict: SOUND WITH FIXES.**

- **Boot risk: none** from the property writes themselves. `resetprop -n` updates the runtime property store without touching `/system` or `/vendor`, `late_start` runs after init has set up property service, and every failure path is swallowed with `exit 0`.
- Flagged the log in `/data/local/tmp` (world-writable scratch directory, world-readable file) and suggested `/data/adb/` with `600` instead.
- Flagged that `late_start` runs after some boot-time consumers have already read the properties, so those saw the GSI values.
- **Play Services risk:** the overrides are global to the property store, not scoped to Play, so every process sees the Pixel 9a identity; `ro.product.first_api_level` and `ro.board.first_api_level` on a device whose vendor and kernel shipped at an older API level create a cross-layer mismatch, and Play Integrity tiers use those values plus key attestation.
- **Correctness:** the profile is coherent for `tegu` on Android 16, but it said the build number `14401865` belongs to the GSI release page and that a `google/tegu/tegu:...` fingerprint is a device fingerprint rather than a raw GSI fingerprint, which the README should say.
- Found a real bug: the read-back loop only checks and re-applies `ro.build.fingerprint` and `ro.product.model`, not the other properties.
- Asked for one consistent file name between the script header and the README.

**Acted on:** log moved to `/data/adb/pixel9a-fingerprint.log` with `600`; README now states plainly that the fingerprint is a Pixel 9a device fingerprint sourced from the factory image page and the GSI page for the build number and patch date; the read-back section was rewritten (see below); the script header now carries the real file name; README gained a "When it runs" section on the `late_start` timing. Not acted on: dropping the two `first_api_level` properties (see the last section).

## Claude (claude.ai, Sonnet 5.5, free plan, Ins account)

**Verdict: SOUND WITH FIXES. "Nothing in it can brick the phone, but the timing probably prevents it from doing its job, and the profile is only half-coherent."**

- **Boot risk: none as written.** Magisk runs `service.d` without blocking boot, the worst case is about three seconds of `sleep`, the script always exits 0, nothing is persisted, and deleting the file always recovers. It added that the risk appears if the script is moved to `post-fs-data.d`, where it blocks boot and Magisk times it out at roughly 40 seconds, and that in that position the `first_api_level` overrides become a real hazard for vold and keystore.
- **Play Services risk, and its main point:** `late_start` runs after zygote, and `android.os.Build` is initialised in zygote, so `Build.FINGERPRINT` and `Build.MODEL` keep the GSI values. Play and GMS use `Build.*`, so Play may still see the GSI identity while `getprop` shows the new one. A device-info app showing `Build.FINGERPRINT` is the honest check, not `getprop`.
- Also flagged: the system, vendor and boot image fingerprints and the `ro.product.system.*` / `ro.product.vendor.*` properties still describe the GSI and the real vendor, so a Pixel fingerprint over another vendor fingerprint is detectable; the reported build is a year old; keystore attestation still reports the real brand, device and patch level.
- **Correctness:** brand, name, device, model, manufacturer, tags, type and description are coherent, the fingerprint format is valid, `tegu` is the right codename, and a first API level of 35 matches a Pixel 9a's launch. But `ro.build.version.incremental`, `ro.build.version.security_patch`, `ro.build.display.id`, `ro.build.flavor` and `ro.build.product` are missing, so the README's "December 2025 security patch" claim was not backed by the script.
- Called the read-back loop close to meaningless: `resetprop -n` followed by `getprop` always agrees, and after the third failed attempt it re-applies but never re-reads, so the log can say `verified=no` even when the last write worked.
- Smaller points: the header file name did not match the file; the log grows without bound; a second fingerprint module will conflict and the result depends on run order.

**Acted on:** added `ro.build.version.incremental=14401865`, `ro.build.display.id`, `ro.build.flavor=tegu-user`, `ro.build.product=tegu` and `ro.build.version.security_patch=2025-12-05`; the read-back now re-reads both values after the loop and requires fingerprint and model together, and the failure line prints both actual values; header file name fixed; README gained the `Build.*` versus `getprop` explanation, a note that another fingerprint module must not be installed alongside, and a note on the partition fingerprints. Not acted on: moving the script to `post-fs-data.d`, and removing the `first_api_level` properties (see below).

## Where they disagreed, and my call

**Where the script runs.** Both said `late_start` is late. Claude proposed moving to `post-fs-data.d`, which is the change that would make the property values land before zygote reads them, but it is also the change that turns a script that cannot affect boot into one that can block it, and it changes the install path this repository documents. I left it in `service.d` and wrote the limitation into the README instead. It is the user's phone and the user's decision whether to trade a small boot-blocking risk for a better chance of Play seeing the new identity; publishing a script that silently moved itself into the boot path is not a change a review should make on its own.

**The `first_api_level` properties.** Gemini said re-evaluate them, Claude said delete them as the riskiest properties for boot and keystore behaviour. I kept them. On a real Pixel 9a both are 35, so keeping them makes the reported profile internally consistent with the fingerprint; removing them leaves a Pixel 9a fingerprint sitting on a device that reports an older first API level, which is its own mismatch. Claude's boot concern applies to `post-fs-data`; at `late_start` the boot-critical consumers have already started. Both reviewers agree they do nothing for Play certification, so if the goal is the smallest possible change, deleting those two lines is the safer edit.

**Verification.** Claude is right that `getprop` after `resetprop` proves little about what apps see. The log line stays, because it does catch a `resetprop` that refused a property, but the README now says plainly that it validates the property store and not the Java layer.

## Who did not review this

The free AI providers on this account that were not reached, and why:

- **ChatGPT, DeepSeek, Kimi, z.ai, Qwen**: the browser was not signed in on those sites, or their editors refused a 12 KB paste. Claude and Gemini were signed in and answered.
- **Groq, Cerebras, Cohere, NVIDIA, Mistral, OpenRouter, Z.ai, Fireworks, SiliconFlow, GitHub Models**: these are API accounts whose keys live in the password vault as write-only secrets, so they can be used by scripts on the servers but cannot be read into a review request from here. No new accounts were created and nothing was paid for.
