# PitchLab Apple App Store readiness

Status: **foundation only, not a release candidate**. The reference is the
private Build 8 development tree (`0a8eca6`, on the locally cached Web
`main` base `abc4b13`). It is not the public release tree. Reconcile upstream
and review the integrated diff before cutting a candidate. The developer
CloudKit bundle and its private profile are not suitable for distribution.

| Gate                 | Evidence required before release                                                                                                                                                                                                                                                                                                                                                                              |
| -------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Playback and history | iPhone and iPad acceptance for listening, audio lifecycle, offline training and history recovery; preserve existing scores and distinguish local, imported and account-only results. Attach exact test/build evidence.                                                                                                                                                                                        |
| Web parity           | Use [the parity ledger](PARITY_MILESTONES.md). Listening, history details, filters and CSV/Markdown do not establish matching, voluntary pitch control, vocal persistence, or comparable trends. Do not infer missing historical conditions or relabel private beta functionality as full parity.                                                                                                             |
| Microphone           | Keep the separate private Monitor experiment out of ordinary builds until the bilingual permission purpose, opt-in/denial/revocation, route handling, audio-session cleanup, bounded foreground processing and no recording/upload are independently verified on approved hardware.                                                                                                                           |
| iCloud               | Keep opt-in explicit. Require isolated two-device development tests for successful synchronization, retry/duplicates, and account changes without cross-account visibility. Approve production schema deployment, rebuild the distribution archive and separately verify production behavior before shipping. Never promote schema as a test or hide a failed sync behind an App Store claim.                 |
| Privacy              | Generate Xcode's privacy report from the exact distribution archive. Re-audit used SDK APIs, microphone and persisted records, private CloudKit, and user-triggered Gist/WebDAV data paths. Verify the public privacy/support URLs and complete the App Store Connect disclosures against the actual enabled binary, not this checklist or a private profile.                                                 |
| Distribution         | Confirm Xcode/SDK requirements at release, use app-specific distribution signing and supported devices, verify version/build uniqueness and a clean archive, review screenshots in both device families and languages, complete accessibility and restore checks, and record approved release/rollback ownership. TestFlight upload, App Store submission and public release are distinct authorized actions. |

The local offline proof build is an unsigned generic iOS build; it is neither an
installable package nor a distribution archive. Never attach profiles, signing
material, device identifiers, exports or personal records to the evidence.

References: [Apple required-reason APIs](https://developer.apple.com/documentation/bundleresources/describing-use-of-required-reason-api),
[Apple privacy manifest format](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files),
and [Apple review guidelines](https://developer.apple.com/app-store/review/guidelines/).

The app's manifest records `CA92.1` for private UserDefaults/AppStorage
preferences and consent bookkeeping. This does not declare any reason to read
other apps' defaults or transfer preference values from those defaults. It does
not settle the App Store Connect privacy questionnaire or attest that a future
signed archive with provider features has no data collection.
