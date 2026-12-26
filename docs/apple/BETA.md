# PitchLab Apple internal candidate

**Pending acceptance.** The [project](../../apps/apple/PitchLab.xcodeproj/project.pbxproj) targets iPhone and iPad on iOS or iPadOS 18 or newer. Both configurations still specify 0.1.0 (12). **Build 12 has already been used.** Before any new upload, verify the latest assigned number in App Store Connect with authorization, choose a fresh higher number and check it in the signed artifact. The next number is unverified.

The Build 6 offline handoff below and the [Build 8 reference](APP_STORE_READINESS.md) describe earlier work. The [Build 12 baseline](WEB_PARITY.md) predates current foreground microphone features. Earlier device checks cannot establish acceptance of this revision.

## Prepare the candidate

1. Record the clean commit, base, integrated tree, toolchain and build inputs. Complete the [review gates](../WORKFLOW.md), including independent privacy and security review. Record each check as passed, failed or pending with its tested artifact. Recheck changed inputs.
2. Run [host tests](DEVELOPMENT.md#command-line) and the [scoped synthetic checks](../VALIDATION.md#native-apple) on disposable iPhone and iPad simulators. Require the designated Debug fixture markers before synthetic Start actions. Use generated input and fake providers. The full UI suite includes audible tests. Check scoring, cancellation, late callbacks, local saves, export boundaries, account isolation, both languages and appearances, large text and accessible labels. Silent Direction runs cannot prove playback conditions.
3. Check standard Release separately. Training is offline by default. Manual transfers require user action. Only a separately authorized [iCloud candidate](ICLOUD.md#internal-testflight-candidate) may enable the Production adapter. Both configurations include foreground microphone features.

```sh
xcodebuild -project apps/apple/PitchLab.xcodeproj -scheme PitchLab \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath .task/DerivedBetaDevice CODE_SIGNING_ALLOWED=NO build
```

The resulting `Release-iphoneos/PitchLab.app` is **unsigned**. Do not present it as an installable IPA. A simulator bundle is a different binary and likewise cannot be installed on a physical device. The native icon uses the five bars of [the Web logo](../../public/logo.svg) on an opaque square. System masking supplies the rounded corners.

## Install on authorized hardware

Obtain explicit authorization for the devices, install route and any microphone use. Use isolated test data. These local checks do not upload a build.

1. Use an existing Apple signing identity and a matching profile for `com.knowsky404.pitchlab` and the intended test devices. Do not use a profile issued only for another app or embed signing files in the repository. If these assets are unavailable, stop at the unsigned build. Signing setup requires the account owner or their approval.
2. For a direct developer install, open the shared PitchLab scheme in Xcode and use the matching development team and profile locally. Run the Release configuration on a trusted, eligible device with Developer Mode where required. For a private registered-device package, archive Release and export a Development or Ad Hoc IPA with the corresponding valid profile and signing identity. Use Xcode’s local export option only. Do not record devices, credentials, profiles or signing configuration in Git. Preserve existing app data. Do not delete an installed app to work around signing conflicts.
3. Record the tested revision, version/build, iOS or iPadOS version, observed installation route and outcome. If sharing a package internally, verify its signature and bundle/build metadata and record its SHA-256. Local device approval does not authorize App Store Connect upload or publication.

## Minimum hardware acceptance

- [ ] Cold-launch and upgrade on iPhone and iPad without losing existing synthetic history. Exercise all four tabs in compact and regular layouts, portrait and landscape, English and Simplified Chinese, light and dark appearances, Dynamic Type and VoiceOver.
- [ ] At low volume, test Settings A4 and Explorer A4/A5 on speaker and headphones. Check stop, replacement, interruption, route loss and background cleanup. Launch, listening, Direction, History and Settings must never request microphone access.
- [ ] Use an isolated test archive with iCloud sync off and no active account check. Opt in to saving answers separately for each of two ten-pair Direction practices at the same interval and app volume. Complete a twenty-pair assessment with its own answer switch off, then another with it on. Verify the score alone for the first and all 20 answers in History only after finishing the second. Check replay, concealed assessment answers, interrupted assessment exclusion, offline relaunch, verified practice comparisons and clearing local details without losing scores.
- [ ] With specific consent, check [foreground input](PITCH_MONITOR.md#session-and-hardware-validation) on each device. Verify both localized system prompts, first grant, denial and revocation. Only Start may request access. Stop, leave, interrupt, change route or background during setup and active input. Require cleanup, no automatic resume and working reference playback afterwards.
- [ ] Test Monitor against a known reference and silence. Check Control, guided replay, delayed feedback and three-trial unassisted Matching at comfortable pitches with headphones. Check low coverage, latency and cancellation. Verify no raw audio file, audio transmission or background capture. Check explicit anchor save and forget. Vocal results should survive relaunch only after an explicit summary save. Verify separate local reports and deletion.
- [ ] For an iCloud candidate, run the [signed checks](ICLOUD.md#signed-two-device-acceptance) in Development before upload and in Production after authorized internal delivery. A standard offline build provides no iCloud evidence. Keep live providers and personal accounts out of the offline checks.

## Internal handoff and recovery

Before upload, require the applicable hardware checks, independent review of the exact archive, [privacy and signing gates](APP_STORE_READINESS.md), build uniqueness, compliance review and explicit authorization. Verify the intended bundle, icon, permissions, entitlements and absence of Debug fixtures. Use internal-only distribution to the approved testers. Record processing, install and post-install checks separately. Hold wider internal testing until the actual TestFlight build passes launch, upgrade, permission and applicable Production sync checks. This checklist authorizes no external beta, submission or release.

On a safety, privacy, signing or data integrity failure, stop rollout and notify the release owner. With approval, withdraw the affected build from testing. A previous build may be expired or unable to read newer data. Prefer a reviewed fix with a fresh build number. Never uninstall to recover data. Reverting code cannot undo server writes, restore deleted local details or revoke copies of exported files.

## Historical notes for Builds 3–6

Build 6 covered playback, Direction v1, local settings and completed history. Its offline scope provided no evidence for live Gist, WebDAV or iCloud. The following notes describe those earlier versions.

Build 3 used the Web app's purple accent in both appearances. iPhone retained the
system bottom tabs. iPad used four text tabs in a centered capsule in regular-width
windows (including landscape) and kept the system tabs when the window was compact.

Build 4 applied the [shared design system](../../Design.md) to Apple page, panel,
text, feedback and action colors in both appearances. The training protocol, audio,
history, sync, and native tab behavior remained unchanged.

Build 5 used system Liquid Glass on the iPad top capsule on iPadOS 26 and
newer. Reduce Transparency and older iPadOS retained the opaque capsule.

Build 5 added an offline training CSV from History. The report describes completed
device summaries and is not a backup or a sync action. See [Apple/Web parity](WEB_PARITY.md).

Build 6 included completed-history filters by mode, pitch interval and local
completion date, and exported the matching device subset. An offline detector
and a CloudKit signing preflight were engineering foundations only. Build 6
did not request microphone access, enable private iCloud, or enroll devices.
