# PitchLab Apple private beta

Version 0.1.0, build 6, for iPhone and iPad running iOS or iPadOS 18 or newer. This document describes a private beta candidate, not an App Store or TestFlight release.

The original playback-only beta (before the Monitor change) covers Tone Explorer, Pitch Direction practice and assessment, completed-round history and local settings. It uses the existing Pitch Direction v1 scoring and does not request the microphone. The optional Gist and WebDAV features are not required for the offline flow. This beta does not certify live provider behavior or private CloudKit sync. A locally configured CloudKit Debug build is not the distribution candidate.

## Prepare the candidate

Start on a clean, reviewed revision. Run the [Apple host and simulator tests](DEVELOPMENT.md) locally. Verify the Release build for generic hardware separately:

```sh
xcodebuild -project apps/apple/PitchLab.xcodeproj -scheme PitchLab \
  -configuration Release -destination 'generic/platform=iOS' \
  -derivedDataPath .task/DerivedBetaDevice CODE_SIGNING_ALLOWED=NO build
```

The resulting `Release-iphoneos/PitchLab.app` is **unsigned**. Do not present it as an installable IPA. A simulator bundle is a different binary and likewise cannot be installed on a physical device. The native icon uses the five bars of [the Web logo](../../public/logo.svg) on an opaque square; system masking supplies the rounded corners.

## Install on authorized hardware

1. Use an existing Apple signing identity and a matching profile for `com.knowsky404.pitchlab` and the intended test devices. Do not use a profile issued only for another app or embed signing files in the repository. If these assets are unavailable, stop at the unsigned build; signing setup must be completed separately by the account owner or with their approval.
2. For a direct developer install, open the shared PitchLab scheme in Xcode and use the matching development team and profile locally. Run the Release configuration on a trusted, eligible device with Developer Mode where required. For a private registered-device package, archive Release and export a Development or Ad Hoc IPA with the corresponding valid profile and signing identity. Use Xcode's local export option, not upload. Do not record devices, credentials, profiles or signing configuration in Git. Preserve existing app data; do not delete an already installed app to work around signing conflicts.
3. Record the tested revision, version/build, iOS or iPadOS version, observed installation route and outcome. If sharing a package internally, verify its signature and bundle/build metadata and record its SHA-256. Public publication and App Store Connect upload are outside this handoff.

## Minimum hardware acceptance

- Install and cold-launch on iPhone and iPad, then relaunch after completing a round. Verify Home, Training, History and Settings are reachable in each layout.
- Start with low volume. Hear A4 and A5 in Tone Explorer. Stop the tone, switch screens and background the app; audio must not resume without a fresh tap.
- Complete one 10-question practice and one 20-question assessment. Confirm the assessment does not reveal answers during the round, completed summaries survive relaunch and interrupted attempts do not create a result.
- Check at least one speaker and one headphones route, with no personal recordings, provider accounts or live sync. Check layout in portrait and landscape. Report only OS, route type and symptoms.

Simulator or unsigned-build results alone cannot establish hardware installation, audibility or interruption recovery. Keep untested devices and configurations explicit.

Build 3 uses the Web app's purple accent in both appearances. iPhone retains the
system bottom tabs; iPad uses four text tabs in a centered capsule in regular-width
windows (including landscape) and keeps the system tabs when the window is compact.

Build 4 applies the [shared design system](../../Design.md) to Apple page, panel,
text, feedback and action colors in both appearances. The training protocol, audio,
history, sync, and native tab behavior are unchanged.

Build 5 uses system Liquid Glass on the iPad top capsule on iPadOS 26 and
newer. Reduce Transparency and older iPadOS retain the opaque capsule.

Build 5 adds an offline training CSV from History. The report describes completed
device summaries and is not a backup or a sync action. See [Apple/Web parity](WEB_PARITY.md).

Build 6 includes completed-history filters by mode, pitch interval and local
completion date, and exports the matching device subset. An offline detector
and a CloudKit signing preflight are engineering foundations only: this build
does not request microphone access, enable private iCloud, or enroll devices.
