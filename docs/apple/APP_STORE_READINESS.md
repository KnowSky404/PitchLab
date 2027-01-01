# PitchLab Apple App Store readiness

**Pending.** The [internal candidate checks](BETA.md) do not clear external TestFlight, App Review or public release. Each route needs separate authorization.

The private Build 8 development tree (`0a8eca6`, cached Web base `abc4b13`) was historical foundation work. Its unsigned build and development CloudKit profile provide no distribution evidence. Build 12 is also historical. Never reuse its build number for another upload.

## Release gates

- **Evidence.** Follow the [review workflow](../WORKFLOW.md) on the exact integrated candidate. Use the [current parity ledger](WEB_PARITY.md) and [validation plan](../VALIDATION.md#native-apple). Record observed results and pending checks separately. Do not promise full Web parity, comparable legacy results or validated physical pitch accuracy.
- **Devices.** Require iPhone and iPad evidence for playback, interruption recovery, offline sessions, history retention, upgrade and recovery. Check both languages, appearances, orientations, accessibility and store screenshots. Keep device-only, imported and private account scores distinct.
- **Microphone.** The app includes [foreground Monitor, Control and Matching](PITCH_MONITOR.md). Verify the signed app's bilingual purpose string, explicit Start, denial, revocation, interruptions, input routes, bounded processing and cleanup on approved hardware. Block release for unintended capture, automatic restart, background input, stored audio or audio transmission.
- **iCloud.** Standard Release excludes the CloudKit adapter. An iCloud candidate requires separate authorization, entitlements, an approved schema and [two-device isolation checks](ICLOUD.md#signed-two-device-acceptance) in the intended environment. Development results do not verify Production. Never promote a schema as a test.
- **Privacy.** Generate Xcode's privacy report from the exact distribution archive. Audit required-reason APIs, SDKs, foreground input, saved summaries, exports, private CloudKit and [manual transfers](MANUAL_SYNC.md). Check public support and privacy URLs, App Store Connect disclosures and export compliance against that binary. Keep credentials, signing material, identifiers, real records and exports out of evidence.
- **Distribution.** Verify current Xcode and SDK requirements, app-specific distribution signing, target OS and devices, version and build uniqueness, archive integrity and rollback ownership. An internal-only export cannot serve as the external candidate.

The [privacy manifest](../../apps/apple/PitchLab/Resources/PrivacyInfo.xcprivacy) declares these [required reasons](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype).

- User defaults (`CA92.1`) cover the app’s own preferences and consent bookkeeping.
- File timestamps (`C617.1`) cover file metadata checks inside the app container. Practice recovery and local archive operations use `fstat` and `fstatat` to check files and detect changes.
- File timestamps (`3B52.1`) cover documents the user selects in Files. [DirectionFileInput](../../apps/apple/PitchLab/ManualSync/DirectionFileInput.swift) compares file identity, size and timestamps during import, inspection and restore. Those timestamps stay on the device.

The manifest explicitly declares an empty `NSPrivacyCollectedDataTypes` array and no tracking. PitchLab has no developer analytics, hosted data collection or third-party SDKs. The optional private CloudKit adapter stores consented scores in the learner’s private iCloud database; Files, Gist and WebDAV are explicit transfers to learner-selected destinations, not collection by PitchLab. Review the actual destination and disclosures separately; no claim is made that all data remains on-device when these transfers are enabled. Xcode Organizer reported a missing collected-data array on the prior local candidate, so require an error-free generated privacy report from the exact signed distribution archive.

Check the packaged manifest against the [API list](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api) and the actual executable again after export. These declarations do not settle the App Store Connect privacy questionnaire.

References: [Apple required-reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api),
[Apple privacy manifest format](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files),
and [Apple review guidelines](https://developer.apple.com/app-store/review/guidelines/).
