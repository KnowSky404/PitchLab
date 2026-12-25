# Developing PitchLab for Apple

## Web file check and optional device settings

In **Settings → Check Web file**, choose an original Web v1 or v2 sync backup or history export up to 950,000 bytes. The screen reports practice and assessment counts. Files containing supported vocal records also show counts by module. Checking a file changes no settings and imports no records. Leave the page or background the app to clear the result. Files may retrieve the selected document from a remote provider.

- A verified sync backup, even with no sessions, shows its original appearance, reference volume, default practice interval, solfège and practice goal. History exports have no preferences. **Restore Web rounds** validates settings but never retains or applies them.
- Choose **Review changes to this device**, compare the current and Web values and select individual differences. All switches start off. Confirm **Apply selected settings** to change only those device preferences. Reference levels and goals preserve integer percentages. The slider supports 1 through 100 in steps of one. A4 and Matching accept the same lower bound as Direction. The 35% default, digital gain formula, timings and assessment interval stay unchanged. Start with low device volume. Equal percentages do not establish equal perceived loudness.
- **Undo settings changes** restores the previous effective values while this preview is open. Reselecting a file, leaving or backgrounding ends the undo window and discards the review. Published settings persist. Newer edits block stale application or undo. No account, consent, language, anchor, history, cloud or provider changes are part of this action.
- Apply and undo submit the selected keys in one main-actor CFPreferences batch in the app’s own defaults domain. Both check the before and after values. A mismatch reports failure and attempts to restore only still-matching, unmanaged changes. Values that changed and returned to the same value cannot be distinguished from untouched ones. This is a local preferences update without a durable transaction log. It makes no crash-durability promise. Undo before downgrading to an older build with a 5% volume floor, or first select a level supported by that build.
- Run WebPreferenceReviewTests and SettingsWaveformTests. With a synthetic Web sync backup, check a 1% level, 10 cents, dark theme, hidden solfège and 61% goal. Check that cancellation does not apply settings, confirm and undo, then reapply and verify the values after relaunch. Check both locales and accessibility text. No playback is needed.
- Direction supports completed v1 trials. Web sync can retain a v2 envelope with only v1 trials. A v2 history export requires at least one supported vocal session. A backup requires valid settings and matching schema and sync versions. An export must report zero skipped records.
- The [vocal checker](../../apps/apple/PitchLab/ManualSync/WebVocalInspection.swift) supports completed schema 2 Control and Matching records from the [Web writer](../../src/domain/vocal/session.ts), including guided, delayed and three-trial unassisted sessions. It checks protocol constants, target and replay policy, capture metadata, trial IDs, metric ranges and relationships, and reconstructed summary counts. This subset requires blank condition fields, null traces and Boolean or null DSP flags. Without frames the checker cannot independently reproduce a score. It does not compare devices or assess audio.
- Canonical field order, printable unescaped ASCII identifiers, UTC millisecond timestamps and supported versions are required. The check cannot establish authorship or prove a file was never edited. Duplicate IDs across modules, unsupported strings, nonempty conditions, stored traces and partial records reject the entire file. Keep the source and use Web for unsupported cases. **Restore Web rounds** accepts the same complete sessions and rejects empty selections. The separate transfer file remains Direction-only. Gist selection is explicit even for one match.

Run WebVocalInspectionTests, WebFileInspectionTests, WebRestoreTests and WebInspectionTests. The synthetic vocal fixture contains one compact Web writer row per line, using 125 constant 440 Hz points, 125 points at 420 Hz for delayed feedback and null points for unassisted trials. The fifth row uses an arch of 50, 25 and 50 frames at 100.0037, 314.1904361638459 and 300.0021 Hz. The second leg rounds to 80 cents when reconstructed from stored differences. Keep the Web decision when rounding obscures the threshold. No audio was captured. For a Files check combine the first four rows with the shared Direction sample using Web parseBackup and exportJSON. Expect four practices and one assessment across one Direction, one Control and three Matching sessions. Check cancellation, background clearing and rejection by Restore Web rounds. Revert the reader and UI change to remove support without migration.

## First run

Use a Mac with Xcode 16 or newer, Swift 6, the iOS 18 SDK or newer and installed iPhone and iPad simulator runtimes. The latest local entry-point checks used Xcode 27.3 and the iOS 27.3 simulator. The deployment target is 18.0. The project has no remote Swift packages, project generators, Web build prerequisites or third-party frameworks.

From the repository root, run

```sh
open apps/apple/PitchLab.xcodeproj
```

Select the shared **PitchLab** scheme, choose an iPhone or iPad simulator and press Command-R. The bundle is `com.knowsky404.pitchlab`. Check the version and build in the [project](../../apps/apple/PitchLab.xcodeproj/project.pbxproj) before packaging. Leave Development Team unset for simulator work. Keep personal signing settings, profiles and distribution credentials out of Git. Simulator installation is not hardware distribution. See the [internal candidate checks](BETA.md) for the separately gated device path.

## Command line

The full test command below includes audible playback. For silent checks, use only the [scoped synthetic cases](../VALIDATION.md#native-apple) on disposable simulators. Choose available device names from the first command. The following examples use the local validation pair. For another runtime, replace the names or use `platform=iOS Simulator,id=<UDID>`.

```sh
xcrun simctl list devices available
swift test --package-path apps/apple/Packages/PitchLabCore
project=(-project apps/apple/PitchLab.xcodeproj -scheme PitchLab -derivedDataPath .task/DerivedData)
xcodebuild "${project[@]}" -resolvePackageDependencies
for device in 'iPhone 17' 'iPad Pro 11-inch (M5)'; do
  xcodebuild "${project[@]}" -destination "platform=iOS Simulator,name=$device" -parallel-testing-enabled NO build test
done
xcrun simctl bootstatus 'iPhone 17' -b
xcrun simctl install 'iPhone 17' .task/DerivedData/Build/Products/Debug-iphonesimulator/PitchLab.app
xcrun simctl launch 'iPhone 17' com.knowsky404.pitchlab
```

The host test reads [shared music v1](../../shared/test-vectors/README.md) from the checkout. The app scheme tests PCM output with Swift Testing and navigates the live app with XCTest. Inspect the screenshots in Xcode's test report. Use disposable simulators for testing. With Web dependencies installed, run `bun test tests/music-vectors.test.ts` against the same file. For Web or shared changes, follow the [local Web verification policy](../WORKFLOW.md) before merge. The hosted Web check runs on pushes to main only. Run the Apple host and simulator checks locally on the reviewed commit for native or shared changes. If hosted Apple verification is separately needed, open Actions → Apple → Run workflow and select the branch to verify. The Apple workflow runs only when manually dispatched; pushes and pull requests do not start it.

## Current boundaries

- **PitchLabCore** defines 12-TET conversions, named notes, signed and absolute cents, and transposition. DirectionRound implements [Pitch Direction v1](../MEASUREMENT.md#pitch-direction-v1) with injectable random draws and caller-supplied monotonic time. It retains full precision and rejects stale playback tokens.
- **App and Features** use native bottom tabs on iPhone and in compact iPad windows, with a centered top capsule in regular-width iPad windows. Simplified Chinese is the initial language. Settings switches the SwiftUI locale and persists the language and reference level locally. Translations live in the String Catalog.
- **Audio** generates finite sine waves in memory. One injected player serializes AVAudioSession changes off the main thread. The main actor owns playback state and cancels pending requests on interruption. Stop and replacement fade the active sound. Tone Explorer covers C2–B6 and uses an 820 ms sine per note, with a 12 ms attack and 35 ms release. Its pitch range is independent of the matching reference limits. Direction uses one buffer per pair and requires a successful AVAudioPlayer finish before accepting input. Only [Pitch Monitor and vocal exercises](PITCH_MONITOR.md) request microphone access, after explicit Start. Matching schedules its reference with the existing capture lease. No background audio or audio upload.
- **Settings → Exchange with Web** uses the [shared Pitch Direction file](../DIRECTION_EXCHANGE.md). The app and UI tests read the wire fixture from the checkout on the simulator host.
- **Settings → Manual sync** previews and confirms [Apple-only Gist and WebDAV transfers](MANUAL_SYNC.md). Run the regular UI suite for simulated transfers without provider credentials.
- **History** stores completed Pitch Direction summaries locally. Vocal summaries require an explicit save and stay in a separate device-only file. Simulator and ordinary builds require no iCloud entitlement. See [private iCloud development and acceptance](ICLOUD.md) before testing on signed development devices.
- **Next** validate real input and output routes and signed account isolation before distribution. See the [remaining parity work](WEB_PARITY.md). Keep raw recordings out of persistence. Accelerate may help future DSP. The core package can be reused by a future macOS client.

## Manual acceptance

1. Start with low device volume. Open Home, follow the daily practice and compare A4 (440 Hz, MIDI 69) and A5 (880 Hz, MIDI 81). Use the minus and plus buttons for adjacent octaves or the menu for a direct jump. Check that the pitch class stays selected, the controls stop at octaves 2 and 6, and changing octaves stops playback without starting a new tone. Check C4 (261.63 Hz) and the sharp spellings. Inspect seven natural and five raised keys. Confirm taps on either half of a raised key select that sharp and taps on the exposed white keys below select the adjacent naturals. Check that larger accessibility text and narrow windows use the chromatic grid with the same controls and labels. Try fast taps, Stop, octave changes, tab changes, navigation back and backgrounding. Audio should never resume without a new action.
2. Check all five Training entries, empty History and local Settings. Relaunch after changing language and volume. Inspect both appearances, portrait and landscape, larger text and VoiceOver. Controls must remain reachable and the selected note identifiable without color.
3. Open Training → Pitch Direction. Select 700 cents and start practice. Check that answers unlock after both tones. Replay the pair, stop or background before answering, then replay again. Check that the pair and trial number stay the same. Answer Higher for every pair and confirm signed feedback, ten questions and a final 5/10. Leave during playback and check that no delayed answer appears on return.
4. From Home open Pitch Direction in English. Choose Assessment and check the 1200-cent default. There should be no replay, immediate correctness or score on early exit. Interrupting playback should end the assessment without a score. Complete a fresh assessment with all Lower answers for 10/20. Relaunch the app. Check History for one practice row and one assessment row with the correct times, intervals and scores. Verify that interrupted attempts and Tone Explorer have no rows.
5. In a Debug simulator use the [synthetic vocal procedure](../VALIDATION.md#native-vocal-practice) for control, matching, cancellation, slow input and explicitly saved summaries.
6. With separate authorization on physical hardware check audibility, clicks, silence after unplugging headphones, route switches, interruptions and recovery. Record only OS, route type and symptoms. Stop if uncomfortable. Simulator playback and matched numbers cannot verify real audibility, timing or perceived loudness.

## Practice pause

After a practice answer, use **Pause for later** and confirm. One unscored place can be saved at a time. The protected device-only file contains a version, random identifier, interval and number answered (1–9). It stays outside device backups, training history, exports, providers and account stores. There are no saved answers, pitch pairs, timings, recordings, credentials or assessment places. An existing place must be consumed or discarded before another can be saved.

After relaunch open Pitch Direction in practice mode. No sound starts on launch. **Continue without a score** consumes the place before playing new pairs at the saved interval. A continuation uses the needed prefix of a fresh, shuffled ten-pair practice round. Its direction counts need not balance, so it cannot produce a comparable score or trial history. It can be paused again after another answer. A user can also confirm discard or start a separate ordinary round without changing the place.

This is an explicit bookmark, not recovery from an unexpected quit before saving or after consuming it. Losing app storage can remove it. A malformed or changed file is never silently replaced. Earlier builds ignore it. Revert the pause UI and helper without migrating scores. Test PracticePauseTests and the two explicitly silent PracticePauseUITests with a fresh isolated simulator per device family. Check an interrupted assessment separately. Do not run audible UI tests.

## Restore completed Web rounds on this device

Use **Settings → Restore Web rounds** with a local copy of a canonical Web v1 or v2 sync backup or history export. This separate action requires local mode, no pending account check and readable storage. The separate **Check Web file** screen can apply selected preferences but never restores training records. A Files provider may fetch the selected document. The app makes no provider request.

This action validates the complete file using the same rules as **Check Web file**. A nonzero skipped count, an incomplete or unsupported session, ambiguous IDs or conflicting content reject the entire selection. The preview shows counts and skips identical copies. Leaving, canceling or backgrounding the app discards the preview. Confirming retains the original Web trial sources on this device, including the Web IDs, results, protocol and capture configuration. No settings are applied or retained. The original document stays untouched.

Direction-only files continue to use the existing protected archive. Inputs with completed Control or Matching sessions store all additions together in a separate protected file, including any accompanying Direction sessions. Both archives are excluded from system backups. Earlier versions ignore the additional archive. Retain the original Web document for recovery and avoid changing these records on older versions. Never restore the same Direction ID on an older build. If such a duplicate already exists, both files remain untouched and the restored list stays unavailable. Preserve both source documents and remove the duplicate local copy using the original older build before upgrading again. Inputs, each archive and each export have separate 950,000 byte limits. Escaping can increase the archive size.

Open **History → Restored Web rounds on this device** in local mode to review individual Direction answers and Web vocal outcomes. Success counts exclude unmeasurable trials. No restored session enters native scores, trends, filters, provider transfers or iCloud. Undo a restore before leaving or starting another selection. After relaunch, swipe a restored round and confirm removal of its local copy.

Use **Export restored Web history** to review the total and vocal counts, then explicitly continue to Files. This creates a readable Web history document containing only restored Web sessions with their original trials. It has no settings, native summaries, traces or audio. The envelope records the Apple app version and export time. Choose a private destination. A storage provider may upload the saved file. The app cannot revoke copies already handed to Files. Keep the original files if the combined export exceeds the limit.

If checking the local archive detects damage or a replacement, the current session hides the copies and disables restore actions until relaunch. The application leaves the file untouched. A verified rollback keeps the original copies available.

Use WebRestoreTests for version, conflict, readback failure, account, relaunch and undo coverage. Exercise WebRestoreUITests on both simulator families. Separately verify the Files flow with a synthetic Web writer backup, cancel the first preview, confirm the second, restart and open full Direction trials and vocal outcomes from History. Test export cancellation, reimport the exported JSON twice into an isolated Web store and compare every trial and the original preferences. Check both languages and confirm iPad headings appear below the top tabs. Verify that undo removes only the new copies and that the exchange and native histories remain unchanged. Use disposable data and never point a test at a personal document.
