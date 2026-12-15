# Reviews

Two independent AI reviewers went over the script and the README on 2026-12-15, before and after the first commit. Later reviews, from AI reviewers that run as GitHub Apps on the pull request itself, are recorded near the end: CodeRabbit, Gitar and cubic. SonarQube Cloud also runs as a GitHub App, but it is a static analysis quality gate rather than an AI reviewer, so it is recorded separately after them. Each section names the reviewer, what it said, and what was done about it.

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

## CodeRabbit (GitHub App, Advanced plan, free for public repositories)

Reviewed pull request #1 on 2026-12-15, first at commit `18de893` (the branch as opened) and then at `1bec567` after the fixes below.

**Verdict: Merge Risk Low, "Change: Feature", nothing blocking.** It raised three architecture findings (two minor, one trivial) and one inline comment (minor). Quoted close to its own words:

- **Inline comment, minor, functional correctness, on the disable instructions:** "After the documented `chmod 755` installation, appending `.off` leaves the script executable. Magisk selects executable regular files without checking the filename suffix, so the script still applies the properties on the next boot." It asked for `chmod -x`, moving the file out of `/data/adb/post-fs-data.d/`, or deletion instead.
- **Minor, architecture:** "The new synchronous hook does not enforce the documented ten-second bound on its work. The timeout compatibility probe runs before the watchdog starts. If no compatible timeout is selected, `resetprop` runs directly, and the watchdog signals only the shell, not the active command."
- **Minor, architecture:** "The early hook can return control after publishing only part of the profile. The two first-API-level values are written separately, failures do not stop the sequence, and neither value is read back or restored... The early hook must either preserve the platform's boot-sensitive values or contain a failed transition before those readers proceed."
- **Trivial, architecture:** "The new log does not provide the documented one-result-per-boot record. If a successful boot is followed by a run killed before read-back, the previous boot's success remains the newest entry, with the same stage marker and no boot identifier."

All four were right, so all four were fixed in `1bec567`:

- The disable instruction now says `chmod -x`, move the file out of the directory, or delete it, and states that a rename is not enough because Magisk runs executable files whatever they are called. The same correction was applied to the `service.d` script's header, which carried the same wrong instruction.
- The watchdog is armed before anything else, including the `timeout` probe. There is no unbounded path left: if no usable `timeout` binary is found, the script logs that and stops instead of running `resetprop` unbounded on the boot path.
- The two `first_api_level` values are written as a pair, read back, and both restored if either one does not take, with an `ABORTED` line in the log, so a half-changed pair cannot reach vold or keystore.
- The log writes a `START` line and then `OK` or `FAILED`, both carrying the kernel's boot id from `/proc/sys/kernel/random/boot_id`, so a run that was cut short is visible.

Nothing it raised was skipped, and it asked for no change to the property list or the install paths. It did not run the script on a device.

## Gitar (GitHub App, `gitar-bot`)

Reviewed pull request #1 at commit `1bec567`. Its verdict line reads "Code Review: Approved with suggestions", with two findings, both on the `first_api_level` pair block that CodeRabbit's review had produced:

- **Edge case: "Pair restore skips props that were originally unset."** Right. The restore was skipped when the property had no value before the run, which left the new value in place for that one property, so the pair could still end up half-changed, just in the other direction. Fixed: a property that had no original value is deleted again with `resetprop --delete`, so both properties are restored in the same sense.
- **Quality: "Aborted first_api_level pair still counted as OK in final log line."** Also right. The last line of the log said `verified=yes` with nothing to say the pair had been put back, so someone reading only the newest line would miss the abort. Fixed: the result line now carries `api_pair=applied` or `api_pair=restored`.

Both were applied in one commit. Gitar did not run the script on a device.

## cubic (GitHub App, `cubic-dev-ai`)

Reviewed pull request #1 twice, once on the branch as it stood after the CodeRabbit fixes and once again after the next commit. Its second pass reports "3 issues found and verified against the latest diff". Concrete points:

- **P1: "The restore skips an originally unset property, leaving it at 35 when the other write fails. Delete originally unset properties with `resetprop -d`, then verify both values before logging the pair as restored."** The same hole Gitar found, and it was fixed in the same commit: an originally unset property is deleted again, both values are read back, and the result line reports `api_pair=applied`, `api_pair=restored` or `api_pair=restore-failed`, with a failed rollback turning the line into `FAILED` instead of `OK`.
- **P2: "An executable but incompatible `/system/bin/timeout` makes `find_timeout()` return before testing `/debug_ramdisk/timeout`; the later probe then skips the script even when the fallback works."** Right, and a real bug: the first executable candidate was taken without being probed. Each candidate is now probed before it is accepted, and a test with a broken first candidate and a working second one confirms it falls through instead of skipping.
- **P3: "The watchdog's timeout path terminates the script with `SIGKILL`, so it does not end in `exit 0`."** Right about the README wording. It now says normal return paths end in `exit 0` and names the watchdog as the one path that does not.
- **P3: "This failure record breaks the documented two-line, boot-correlated log format."** Right. The rejected-properties line now carries the boot id too, and the README describes the optional third line and the single-line `SKIPPED` paths.
- **P3: "The watchdog itself runs `sleep`, so this blanket claim is inaccurate."** Right. The README now says there is no `sleep` in the property path and that the watchdog's own sleep is bounded.
- **P3: the file list in the risks section omitted the `post-fs-data.d` location.** Right, it now names the chosen script in either directory.

Everything cubic raised was acted on, in two commits (code, then README).

## SonarQube Cloud (GitHub App, `sonarqube-cloud-us`) - static analysis, not an AI reviewer

Ran its automatic analysis on pull request #1 and reported "Quality Gate passed": 0 new issues, 0 accepted issues, 0 security hotspots, 0.0% coverage on new code (there are no tests in this repository to measure). **It produced no findings**, and it did not comment on the script's logic, the property list or the boot-safety design. Its result is a static quality gate, not a review of the approach.

## Who did not review this

The free AI providers on this account that were not reached, and why:

- **ChatGPT, DeepSeek, Kimi, z.ai, Qwen**: the browser was not signed in on those sites, or their editors refused a 12 KB paste. Claude and Gemini were signed in and answered.
- **Groq, Cerebras, Cohere, NVIDIA, Mistral, OpenRouter, Z.ai, Fireworks, SiliconFlow, GitHub Models**: these are API accounts whose keys live in the password vault as write-only secrets, so they can be used by scripts on the servers but cannot be read into a review request from here. No new accounts were created and nothing was paid for.
