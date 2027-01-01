# Browser and audio validation

## Web W2b Home, records and settings

On Home, check mode, count, saved interval, current volume, local saving and interruption guidance before Play practice. Start explicitly, verify the first pair exactly once and complete ten answers with nine advances. Check the 20th action shows results and the 21st opens the current review. Training setup must remain silent. Test double activation, sound check, delayed unlock, Back, Forward and reload. Confirm a completed assessment outside the three recent sessions remains directly reviewable. Prior practice evidence stays in the tip and in Records.

Check visible filter labels, date validation, one-line percentages, scroll and expanded rows on return. Check all settings groups, exports, restore and clear boundaries. Re-entering comparison records must always require fresh access. Verify the version under About, new records and exported headers while retaining old versions. Compare both languages and themes at 160, 320, 375, 390 and desktop widths with a keyboard and reduced motion. Keep physical and production checks separate.

## Web W2a training

Run `e2e/focus-rounds.spec.ts` and the complete browser suite. Use the actual production build on local Wrangler with synthetic input. From Today choose Direction, verify mode, interval, volume, local saving and interruption rules, then start explicitly. From Practice setup through the result count Start, ten answers and nine Next actions (20), then open this round’s detail (21). From Today through a default assessment count setup, mode, Start, twenty answers and nineteen Next actions (42). Replay, non-default settings and optional review are separate actions.

At 320×568 and 160 CSS px equivalent zoom, verify visible keyboard focus, hit areas and local scrolling of wide tables. Check both languages, themes and reduced motion. During a round hide global navigation and preserve Back, Exit to Home, volume and immediate stop. Check that audio completion never takes focus from a different control. At normal size compare answer centers before and after submission (≤8 CSS px). Check actual pointer targets and rapid repeated activation. No assessment feedback, replay or previous results may be exposed before completion.

Check result conditions and distinguish a completed score, committed write and verified history. A failed final write must leave this round reviewable in place without a second write. Repeat starts a fresh block by explicit gesture. Test permission reset, pending actions and cancellation of discard before replacing comparison results. After an adaptive boundary stop retain the rest notice and return to instructions. Use synthetic streams for microphone tests. Check denial, late permission, interrupted capture and cleanup. Keep physical audio, assistive technology and safe-area verification separate.

## Web W1 navigation

For the W1 Web shell, run `e2e/navigation.spec.ts` and `e2e/home-paths.spec.ts`. Check all 16 existing addresses and `/train` on direct entry and reload. Keep the level in `/direction?level=25`. Verify one current destination among Home, Train, Records and Settings. On desktop check the 64–72 px rail and labels on hover and focus. On mobile check bottom clearance and hit targets with touch. At 160 CSS px let the four controls wrap in document flow. Check keyboard focus, responsive reflow and reduced motion in both languages and appearances.

From Home, open Pitch Direction and explicitly start in two actions. From Train, visit all 12 entries in Listening, Voice, Rhythm and Tools. Back must restore the originating link and position. Recheck Back and Forward after a viewport change. Open the most recent completed assessment even when three newer sessions are on Home. Return to filtered History from comparison records. Recheck expanded rows against the verified snapshot after a deletion in another tab. Keep the filters in this document and require fresh permission for comparison records. No navigation alone may start playback, capture or a new exercise.

In Tone Explorer, verify all twelve notes, optional fixed-do labels and letter shortcuts at 160, 320, 390 and desktop CSS widths. Check the piano layout and the compact rows in both languages. Tab through every note without playing. Check visible focus, controls at least 44 CSS pixels across and no horizontal page overflow. A focused white key must leave the sharp keys on either side visible and tappable. In `e2e/explorer.spec.ts`, tap a sharp and stop. H must do nothing in navigation. Focus a piano key, use H for A4 and change octaves. Verify 440 Hz and 880 Hz, with no microphone request or training write.

Delay each of the six listening and rhythm practice chunks. From the training catalog and on a direct visit, use the keyboard to reach the volume slider or Done before the instructions load. Keep focus there when loading finishes. Check Back before completion and explicit reload after failure. With no active control, focus the instructions. Loading alone must never start audio, request the microphone or write records.

In `e2e/lazy-recovery.spec.ts`, block the six individual practice modules and both entries to the shared comparison module. Check keyboard access and narrow screens. While offline, keep the Home link and browser history usable. Reconnecting must only enable Reload. A persistent failure must offer both actions again. Restore the module and explicitly reload the same route. Verify no automatic retry, playback, microphone request or write, and compare the synthetic unfinished assessment, settings and archived exchange before and after recovery.

Delay the comparison module, leave before it loads and check that its late arrival cannot start practice or open the separate records database. After it loads, visit both pages offline in the same tab. Access to records still requires explicit permission. Verify Home and ordinary History load without the comparison module.

Use Bun 1.4.4 and Node 24. Install the locked dependencies with `bun install --frozen-lockfile`. Run `bun run check`, then `bun x playwright install --with-deps chromium firefox webkit` and `bun run test:e2e`. On Linux, Firefox needs an output device. Start PulseAudio (e.g. `pulseaudio --start --exit-idle-time=-1`) on a headless runner. A virtual sink suffices. Playwright builds the app and starts Wrangler locally on 127.0.0.1:4173. Keep that port free.

### Opt-in keyboard traversal on macOS WebKit

The default three-engine browser suite keeps plain Tab and Shift+Tab. Do not change macOS or Safari keyboard access settings to make a test pass. On macOS WebKit, a separate opt-in project uses Option+Tab (and Option+Shift+Tab) for the same sequential-control assertions. This is a test-runner input convention, not a product behavior change: the focused control, accessible text, visible focus, order, keyboard activation and other assertions remain the same.

Run `bun run test:e2e --config=playwright.mac-webkit.config.ts --project=mac-webkit` on macOS only, with an authorized audio environment. The independent dependency preflight checks actual WebKit version and the platform's traversal on neutral HTML before any product test. It verifies that ordinary Tab skips the non-input controls, while Option+Tab reaches them in both directions. If that baseline differs, stop and report it; do not disable the preflight or modify the user's settings. The project uses the same local Wrangler build and server as the default suite.

For a silent-only run, select only the original tests whose fixtures silence all scheduled gain or do not initiate playback, using Playwright's explicit `--test-list`. Record the exact selected and omitted cases, the separate preflight count, all initial failures and retries, and the actual platform/software versions. Do not count omitted tests or the preflight as product passes. Do not infer actual hearing or device latency from this run. The opt-in lane supplements, but does not replace, the supported Codex Cloud three-engine validation or physical-device acceptance.

In Pitch Direction practice setup, use the keyboard to select each of the eight existing gaps. Check the selected semitone equivalent, including 100 cents for one equal-tempered semitone and 1200 cents for an octave. Verify English and Chinese at narrow and enlarged sizes. Selection must preserve focus, the saved default and the existing button labels, without starting audio or writing history. Hide the practice guide in assessment, during questions and on results.

The Direction keyboard fixture sets initial gain, scheduled values and linear ramps to zero while preserving native oscillator completion. In Pitch Direction, start, replay a practice pair and play the next pair using the keyboard. Once playback ends, Tab must reach Higher and then Lower without first crossing End session. In both modes, moving focus to Cancel audio during playback must keep focus on that control when it becomes End session.

After a non-final keyboard answer, verify focus on practice feedback or the neutral assessment confirmation. Holding Enter must leave the pair paused. Use Tab to reach Play next, then End session, and Shift+Tab to return. At 320 and 160 CSS pixels check that navigation does not cover the focused action. Verify explicit continuation and stopping in both modes in `e2e/direction-keyboard.spec.ts`. On wide and narrow screens, double-click Play next during an assessment. Playback must continue until the user explicitly cancels it.

After a completed ten-pair Web practice, check that the optional humming cue follows the last pair’s actual rise or fall even when answered incorrectly. Keep it after the summary and last answer, outside live regions, with no new focus stops, playback, microphone access or stored fields. It must be absent during practice, on stopped or invalid rounds, in History and throughout assessment. Verify both languages, narrow screens and 200% zoom.

A restored non-preset practice goal remains visible in Settings and continues to apply to the same recommendation rule. On Web Home, verify that 89% requires 9 correct answers out of 10 in each of the two latest matching completed Pitch Direction practice rounds. Check zero and one matching round, changed volume, the 10-cent minimum preset, deletion and reimport. After a commit, withhold tip scores and the link until the latest read completes. If a refresh after save, deletion or Web JSON import fails, keep them hidden until page reload, even after another checkpoint, failed write, deletion attempt or reimport. A delayed read must not replace a newer imported snapshot or a goal and volume selected while it was pending. The link selects only the pitch gap. It must leave the current volume, default interval and stored records intact and wait for an explicit start without writing records or requesting audio or microphone access. Use synthetic fixtures in `e2e/practice-advice.spec.ts` and `e2e/direction-results.spec.ts`.

Import synthetic incomplete, abandoned and invalid Pitch Direction assessments. Verify progress without scores or trial tables in History and recent activity. Check that CSV retains rows with feedback fields blank, Markdown counts partial work without scoring it, and filtered JSON preserves the original trials. Confirm that a completed assessment still shows all 20 rows.

History filter checks distinguish no matching sessions from empty storage and reject reversed local date windows without changing stored records.

The suite exercises Web Audio scheduling and completion events, real browser IndexedDB, navigation and reload, a mobile viewport, both session lengths, assessment concealment, filters, settings, export and deletion. Fault injection covers blocked storage and unavailable audio. The explorer test observes oscillator frequencies without replacing playback. Bun tests use injected clocks, deterministic random draws and fake-indexeddb.

Mocked provider tests exercise first upload, repeat upload and download after reload without entering a file name or ID. Check that duplicate secret Gists require selection. For live verification on a separate device, follow [Manual sync](SYNC.md) using disposable data.

In `e2e/restore-status.spec.ts`, intercept both kinds of download. Cancel before committing, abort a local transaction, then delay or reject a review after commit. Check that a saved download stays distinct from a failed write in both languages at 320 CSS pixels. Return to Settings while a newer import is pending and invalidate a review from another tab. Verify the lock, credential clearing, the separate backups and reload recovery without another write or automatic request.

## Pitch and amplitude

Run `bun test tests/comparison.test.ts` and `bun run test:e2e e2e/comparison.spec.ts` alongside the full gates. Check the [fixed protocols](WEB_SPEC_0.4-0.5.md#d--fixed-comparisons-in-memory), endpoint draws, modulo rejection, gain cells, all eight order rules, answer timing, duplicate guards and replay cap. On silent native clocks complete both modes of both exercises. Always choose the first option and require exactly half correct. Check visible and accessible feedback, exact replay, cancellation before and after playback, late unlock, volume, interruption, backgrounding, navigation and restart. Confirm the three examples never create results. Check both languages, keyboard access, narrow screens, dark appearance and enlarged text. Verify that reload and returning to the previous bundle discard results without touching legacy records. No physical audibility or calibration is established.

## Exercise record isolation

Without cross-tab notifications, recheck on focus and entry to History or Home. Start a full Web backup, hold its first read, delete a synthetic row, then release the read. No late download may start. A new explicit backup must contain only surviving valid rows, even if other rows are unreadable.

For History and Home, delay or fail a read after a committed change. Hide record details, totals, assessment evidence, shared entries and trends until verified. Disable selected JSON, both CSV files and the report. Single-session downloads must disappear with the rows. Keep the full Web JSON backup available from a fresh database read and leave the import controls usable. Check a second tab, an edit under the same ID, duplicate clicks, cancellation, late results, reload and both languages at 320 CSS pixels. Verify exported contents against durable synthetic rows with no extra writes. See `e2e/history-guard.spec.ts` and `e2e/practice-advice.spec.ts`.

In `e2e/history-guard.spec.ts`, deliver the opening toggle during a real pending verification. Require exactly one correct file for Session JSON, Selected JSON, both CSV files and the Markdown report, including on duplicate activation. Retire pending downloads on close/reopen, filter changes (even a return to the same selection), invalidation, page exit and unmount. Keep the database checks and original timeouts. Use the unchanged full backup path to recover only the durable rows.

For ordinary Web JSON in History, check both languages in `e2e/import-status.spec.ts`. Opening the picker retires the previous outcome. Cancel the picker, dismiss confirmation, cancel a delayed read or leave History while reading. None may start a write. Deliver old reads and errors after another selection. Verify a single active import, explicit status and keyboard access. After storage starts, disable further selection through refresh, including on return to History. In `e2e/practice-advice.spec.ts`, supersede that refresh with a newer pending, failed or successful read. Only the latest published snapshot permits a completion message. A committed import with a failed history refresh must advise reloading to verify the records. Never retry automatically.

In History, use a synthetic Web backup containing a completed session identical to a shared Web entry and an unfinished assessment. Dismiss the merge, then simulate a synchronous failure on the second insert and an abort after it succeeds. In both cases verify the original sessions and shared archive after reload, with no unhandled request errors. Retry explicitly. The ordinary JSON export must retain the original IDs, writer strings and ordered trials, including the unfinished assessment. Only the redundant shared Web entry should disappear. Check the retained Apple source bytes. See `e2e/exchange-delete.spec.ts`.

Run `bun test tests/comparison-records.test.ts tests/exercise-store.test.ts tests/exercise-isolation.test.ts tests/storage.test.ts tests/vocal-compat.test.ts tests/exchange.test.ts`. Use synthetic fixtures. Verify the [format limits](EXERCISE_RECORDS.md), closed protocol list, completed-only records, recomputed summaries, conflicting IDs, quota rollback, deliberate retry, stale reviews, future versions and complete export at capacity. Reopen legacy v1 and mixed v2 stores and compare settings, synthetic traces and original exchange bytes. Confirm the legacy operations cannot clear exercise records and exercise operations never open the legacy database.

Run `bun run test:e2e e2e/local-results.spec.ts e2e/comparison.spec.ts e2e/exercise-store.spec.ts e2e/history-assessment.spec.ts e2e/assessment-evidence.spec.ts` in Chromium, Firefox and WebKit. The exercise fixture loads a separate test-only bundle on a disposable local History page. Check native IndexedDB rollback after a second insert fails, concurrent changes, selected and complete exports, repeated restore, deletion, confirmed clear and survival across an app reload. Check that the app never opens the exercise database while listening, scoring, or showing legacy History. Require an explicit access choice, preview and confirmation for a new save. Inject a quota error, keep feedback visible and retry with the same ID. Exercise selected and full exports, filter changes, duplicate import, forged records, hidden pages, conflicting snapshots, delete, clear and recovery. Check that rollback to the prior bundle preserves both datasets. Never use actual learner files.

Check [writer versions](EXERCISE_RECORDS.md#writer-versions) on both comparison protocols. Mix padded legacy rows with alpha, beta and rc rows. Reopen and export, verifying exact identifiers, versions, trials and recomputed summaries. Reject malformed versions, conflicting IDs and stale confirmations without partial writes. In a disposable profile, leave a delete or clear pending in the old reader, import a prerelease row with the compatible reader and verify that the old operation cannot commit. Check that the old reader refuses the mixed store and the compatible bundle recovers every original row unchanged. Retain this compatible bundle for rollback.

## Bounded Web playback

Run `bun test tests/tone-schedule.test.ts tests/audio-engine.test.ts tests/explorer-playback.test.ts` and `bun run test:e2e e2e/tone-schedule.spec.ts` alongside the full suite. Use synthetic events and a silent output. The isolated browser fixture bundles the engine source for a gesture-driven button and intercepts gain automation to send zeros to native audio nodes. Require no allocations for an invalid tail, then two starts 600 ms apart, 400 ms durations, independent peaks scaled once and a single successful result. The Settings test uses the app bundle and holds resume pending through a volume change, page exit, hiding and navigation. Releasing the old promise must allocate zero oscillators.

Use the fake clock and node tests for late resumes, duplicate callbacks, cancellation between starts, an expired lead, interrupted contexts, setup failures and both timeouts. Require disconnection of partial graphs and an explicit gesture to retry. Compare the original Direction frequencies, ramps and fixed gain and check Explorer notes outside the explicit band. These tests establish scheduled values and lifecycle behavior only. Physical output, timing and audibility still require device checks.

## Fixed-level assessment evidence

Run `bun test tests/assessment-evidence.test.ts tests/assessment-history.test.ts` and `bun run test:e2e e2e/assessment-evidence.spec.ts e2e/history-assessment.spec.ts` in addition to the full gates. Import a synthetic completed 10/20 Direction assessment and an abandoned assessment under the same conditions. Check the [expected limits and exclusions](WEB_SPEC_0.4-0.5.md), progress counts and unchanged selected JSON. Filter to abandoned only and verify there is no interval or score. Reload in English at 320 CSS px. Inspect larger text, dark appearance and keyboard navigation separately. No microphone or live provider is needed.

## Manual release checklist

Run the following on each row below. Record browser/OS version, output route, pass/fail and reproduction steps without device identifiers or learner data. Use a disposable browser profile for deletion tests.

1. Load each route directly over HTTPS, refresh, and use back/forward. Try portrait, landscape, zoom, light/dark system changes and keyboard-only navigation. Inspect focus, contrast and touch targets.
2. Start at low volume. Check that no audio starts before interaction. Test A4, adjust the level, tap white and black keys rapidly, use shortcuts and move to A5. Verify pitch doubling, silence on stop/navigation/backgrounding and no clicks or overlap. Returning from the background must not start a new tone. Compare speaker and headphone output.
3. Complete ten practice trials. Check replay identity, signed feedback, no answers during playback and one score per answer. Start another group and leave, cancel or change volume. Check status and missing counts.
4. Complete a 20-trial assessment. Check two distinct tones, silence in the gap, no answer hints or replay, post-session details and balanced directions. Try a call, lock/unlock, backgrounding and output disconnection. Check cancellation and recovery on the next explicit gesture.
5. Refresh, filter history and verify protocol-specific trends and JSON counts. Finish vocal rounds, then newer direction or incomplete rounds: the dashboard still shows the three newest vocal groups at most, with five completed rounds per group. History keeps all groups and matched comparisons. Exercise single deletion, cancel a clear operation, then confirm it. Check a restricted-storage profile for a visible warning. Check silent mode and audio interruption handling on iOS/iPadOS.

| Physical environment         | Status  |
| ---------------------------- | ------- |
| iPhone Safari                | Pending |
| iPad Safari                  | Pending |
| macOS Safari                 | Pending |
| macOS Chromium and Firefox   | Pending |
| Windows Chromium and Firefox | Pending |

Linux browser automation, including WebKit, cannot establish real-device audibility, latency, loudness, click suppression or Safari compatibility. Do not release on the strength of automated checks alone.

## Synthetic vocal checks

In guided and delayed Pitch Matching setup, both hold and tolerance controls must describe the selected continuous duration, target tolerance and 45-cent peak-to-peak limit. Check both languages and switch to unassisted mode to confirm the hint disappears. Run `bun run test:e2e e2e/matching-hold.spec.ts` without starting the microphone.

Run `bun run test:e2e e2e/matching-range.spec.ts` without starting the microphone. In both languages, reversing the comfortable range for random or listed targets must disable Start and explain the error on both fields. Equal and decimal bounds are valid. A listed target outside the range must still block Start.

Run `bun test tests/yin.test.ts tests/score.test.ts tests/storage.test.ts` and `bun run test:e2e e2e/vocal.spec.ts`. The browser fixtures supply generated MediaStreams through the permission boundary. Real worklet processing, scheduling, capture cancellation, hidden feedback, database reads and downloads run in the local production bundle. Only disposable test data is used.

Linux Bun 1.4.4 reference run on 2026-12-14, using 16, 44.1, 48 and 96 kHz sample rates, 11 fundamentals from 65 through 1000 Hz and four steady waveforms per frequency including a dominant second harmonic. Of 176 frames, all were voiced. Maximum absolute error was 3.876 cents and mean absolute error was 0.287 cents against nominal pitch. The fourth waveform is slightly detuned. Processing p95 was 0.71 ms in one local run. Targets are under 10 cents for this set, under 30 cents for the 220 Hz sweep and vibrato fixtures, and processing p95 below 5 ms on the reference runner. Timing varies under load and is reported separately from accuracy. The first estimate requires 64 ms of samples, followed by 40 ms hops and approximately 120 ms visual updates. End-to-end hardware latency is unknown.

Synthetic silence, seeded noise, clipping and quiet input must return null. Test recovery after interruptions. Early detector revisions selected a longer period at 880 Hz and folded out-of-band tones into range. Keep the regression fixtures. A missing fundamental, strong higher partials, aliasing, room reflections, automatic processing and multiple voices can still mislead the detector. The fixtures cannot establish real-voice robustness or device acceptance.

## Physical vocal acceptance — pending on every platform above

Repeat with built-in and available external microphones, speakers and headphones. Record OS/browser, route category, symptoms and approximate end-to-end latency. Avoid personal identifiers and recordings.

1. Check no prompt on page load. Deny, retry, grant and stop. Cancel an outstanding prompt, grant late and check that the browser mic indicator clears. Test navigation, background, screen lock, calls, muted input, unplug and reconnect. Require a fresh gesture for restart.
2. Test gentle hums, pauses, weak input, ambient noise, unvoiced consonants, vibrato and register transitions. Compare estimates against a trusted source. Document octave mistakes, visual delay, gaps, stutter and power use. Verify anchor save, reuse and forget. Stop for discomfort.
3. Try all five control movements. Confirm midpoint and net change, coverage and separate insufficient results. Check audibility and completion of each reference, quiet-room leakage without humming, identity on replay, timeout, signed guidance and stable hold.
4. Inspect delayed and three-trial unassisted feedback with a screen reader, another history tab and exports. No interim pitch clues. Compare matched conditions, real latency, accidental feedback and acoustic leakage across routes.
5. Review mixed history after reload and JSON re-import. Check trace opt-in, user notes before sharing reports, deletion, storage exhaustion and v1/v2 backup compatibility on disposable devices. Confirm no audio, persistent identifiers or credentials in exported or synchronized files.

### Octave stress regression

At 44.1 and 48 kHz, synthesize MIDI 36–83 with three phases and fundamental amplitude ratios of 1, 0.2, 0.05 and 0 relative to harmonic two. With ratio zero the expected pitch is the actual remaining sine. The original integer comparison mistook 222 of 288 ratio-0.05 cases for the octave. With fractional residual checks, all 1,086 in-band estimates were within 1.70 cents and 66 out-of-band signals returned null. This fixture contains no room noise. Do not extrapolate the minimum detectable ratio to real voices.

## Pitch Direction exchange

Run the [cross-platform checks](DIRECTION_EXCHANGE.md#local-storage-rollback-and-acceptance). Check full and summary labels, exact source bytes after transfer in either direction, old readers, signed-out account collisions, stale previews, clear behavior and preservation of voice traces and preferences. Use only simulated providers in CI.

For the Web exchange deletion guard, run the synthetic storage tests and e2e/exchange-delete.spec.ts in all three engines. Check malformed and conflicting archives, stale selection and clear scope, synchronous enqueue failures, abort after successful requests, and refresh failure after commit. Verify both stores after reload. Compare downloaded bytes including line endings. Restore valid synthetic downloads twice in a clean browser context using only intercepted reads and verify that the source remains unchanged. Do not use real providers or learner data.

## Native Apple

Use the [Apple guide](apple/DEVELOPMENT.md) for host vector tests, simulator checks and playback acceptance. Keep the Web gate above. Simulator tests cover navigation, note changes, play and stop, localization, direction practice through summary, background recovery, replay, hidden assessment feedback and early exit. Check the host tests for balance, omission handling, response timing and late callbacks. Check both appearances and widths visually. History checks cover relaunch, interrupted assessment exclusion, duplicate IDs, invalid data, deferred uploads and account changes using an in-memory transport. Run [manual sync verification](apple/MANUAL_SYNC.md#verification) on both families with synthetic provider responses. Check preview cancellation, readback, rejected Web files, credential isolation and stale writes. Follow [signed two-device acceptance](apple/ICLOUD.md) separately. Physical playback, audio interruption and assistive technology acceptance remain separate.

For Settings, select `PitchLabTests/SettingsWaveformTests`, `PitchLabTests/WebPreferenceReviewTests` and `PitchLabUITests/SettingsReferenceTests` on each disposable Debug simulator. Follow the [local settings review](apple/DEVELOPMENT.md#web-file-check-and-optional-device-settings) for a separate synthetic Files check. Reserve `PitchLabTests/SettingsAuditionTests` for authorized playback tests. Check the synthetic A4 waveform (440 Hz, 820 ms, 12 ms attack, 35 ms release, peak gain 0.16 times the level), rejected parameters and exclusive playback ownership. Both languages must show Play, Stop, and natural completion after a matching silent Home marker. The one-second test delay verifies UI transitions only. The cancellation test holds the silent output until explicitly stopped, failing after 20 seconds. Verify tab departure, a level change and scene inactivity each restore Play before the timeout. With separate hardware approval, check volume changes, leaving Settings, interruptions and route loss stop the preview without automatic restart. Never start the full audio suite in a silent run.

For Tone Explorer, run `ExplorerShortcutsTests`, `PitchLabTests/ExplorerPianoTests` and the non-playing checks in `ReferenceToneTests` (`rejectsUnsafeParameters`, `explorerDecodesAs820MillisecondsOfMonoPCM`, `playsA4WithSoftEdgesAndConservativePeak`). Check `VocalIntegrationTests/referenceUsesWebTimingWithSeparateExplorerBounds` as well. The single reference now has 39,360 mono frames at 48 kHz. Count 220 A4 cycles in the middle half-second and verify the envelope. Do not run the full playback suite during silent testing.

At default text size on an iPhone 17 and iPad, run `PitchLabUITests/PracticeTests/testSilentExplorerPianoKeys` with a disposable simulator and the matching silent Home marker. Check 44 pt targets, seven adjacent white keys, five raised keys and taps on both sides of C♯ above C and D. Inspect the selection checkmark, natural and sharp labels and white key exposure in both appearances. The silent fixture tests interaction and completion only. It does not measure sound or the 820 ms duration.

Run `PitchLabUITests/PracticeTests/testSilentExplorerShortcutLabels` and `PitchLabUITests/PracticeTests/testSilentExplorerOctaveSteps` on disposable Debug iPhone and iPad simulators. Verify the grid fallback at accessibility text sizes and when the piano cannot fit. At default text size, each raised key reserves 45 pt to allow for frame rounding above the 44 pt minimum. With the 4 pt gap, the piano requires 343 pt after padding. Check the grid at 342 pt of available content width and the piano at 343 pt. Check both languages, light and dark appearance and larger text. In a regular iPad window, verify the localized heading starts below the top tabs, with no title behind the capsule. Compact windows keep the inline title. On iPad each note should show its letter and expose it separately from the note name and optional syllable. Check that the focus button title, idle hint and focused status follow the in-app language independently of the system language. After focusing the keyboard control, W selects C♯ in the current octave. iPhone must show no keyboard binding. Both tests require the silent Home marker.

Run `PitchLabUITests/PracticeTests/testSilentExplorerStartingNotes` in the isolated simulator. Verify Training opens C4 (Do, approximately 261.63 Hz) and Home opens the A4 octave lesson (La, 440 Hz) in both languages. Both open idle.

From Home’s idle A4, step down twice and up four times. Verify the selected pitch class, accessible octave range and both button states at each step. Lower is disabled at octave 2 and Raise at octave 6. Stepping alone must not start playback. Jump to A4 through the menu. With the silent output held past normal completion, raise one octave. Expect A5 at 880 Hz and a return to Play without an error before the 20-second fixture deadline. Physical keyboard behavior, VoiceOver speech and audio output require separate checks.

For imported Web Direction detail, open a completed fixture in native History and expand Training conditions.
Verify the protocol, frequency range, volume, gain and feedback policy. Verify the first trial's pair,
signed cents, recorded response time and replay count against the original source. Apple summaries
must not show Web conditions or fabricated trials. Filter by imported Web trials, verify the imported
Apple summary is absent, then clear the filter and verify it returns. Shared-source filters cannot
export unrelated device records. The wire bytes, export formats and CloudKit summaries remain unchanged.

For the native practice summary, retry one pair twice and another after an interruption. Expect two retried pairs, with response time measured from each final playback completion. A clean practice shows zero. Assessments and unfinished rounds never show the retry count. This detail is not saved to History.

Native History can export matching completed device summaries as JSON, CSV or Markdown.
The pitchlab-apple-history-report.json file is a versioned analysis report, not an import/backup:
each row has UTC completion, mode, cents, correct answers and total. It omits persistent IDs,
per-trial data, imported exchange sources and any iCloud-only scores. Verify deterministic output,
device-only selection, independent backup rejection and Files export without writing on cancel.

### Silent Direction interaction tests (Debug simulator only)

Use an isolated simulator and select **only** these six tests, one destination at a time. The full suite and the original Direction tests use real audio.

```sh
xcodebuild -project apps/apple/PitchLab.xcodeproj -scheme PitchLab -configuration Debug \
  -destination "platform=iOS Simulator,id=${SIMULATOR_ID:?choose a disposable simulator}" \
  -jobs 1 -parallel-testing-enabled NO -test-timeouts-enabled YES \
  -default-test-execution-time-allowance 180 -maximum-test-execution-time-allowance 240 \
  -only-testing:PitchLabUITests/DirectionTests/testSilentPracticeReplayAndSummary \
  -only-testing:PitchLabUITests/DirectionTests/testSilentPracticeReplayAndSummaryEnglish \
  -only-testing:PitchLabUITests/DirectionTests/testSilentAssessmentEarlyExitAndInterruption \
  -only-testing:PitchLabUITests/DirectionTests/testSilentAssessmentSummaryWithoutIndividualAnswers \
  -only-testing:PitchLabUITests/DirectionTests/testCancelThenClearOnlySavedLocalPracticeDetails \
  -only-testing:PitchLabUITests/ManualSyncTests/testExchangeShowsDistinctSourcesInHistory test
```

Require all six named tests to execute and pass with zero skips on each destination. The exchange test uses a simulated provider and the shared fixture. The five Direction tests require a fresh history UUID matched by an explicit launch argument and a matching Home marker within ten seconds before starting. A one-second cancellable wait replaces audio output, with completions at four seconds or later rejected. Repeat both practice tests with large accessibility text in dark mode. Verify localized practice mean and median in that order, each with a separate integer millisecond value before the retry count. Require no practice median in the assessment summary. Verify the same two values after relaunch in History and their absence after practice details are cleared. In the simulated Direction exchange, expect 130 ms for both Web practice values and no timing for the Apple score. Check final replay timing and half-millisecond rounding with `DirectionPracticeTimingTests`. Expect one retry element with a localized name, a separate numeric value and a timing explanation below it. Check spoken order and repetition separately with VoiceOver. It cannot establish audio fidelity, hardware interruption handling or actual playback timing.

#### Suggested practice setup

Run the Apple PracticeComparisonTests, DirectionPracticeGoalTests, DirectionSetupTests and PracticeGoalTests. Verify the two most recent matching scores (9/10 and 10/10 at 200 cents, 35% volume) suggest 100 cents at 89% and 200 cents at 100%. Check the smallest preset, a lower prior score, changing scope, clearing and simulated or missing evidence. The simulator-only example requires both silent session and advice UUID arguments matching the isolated test history. It exercises presentation without inserting records. Inspect both languages, regular and compact widths, and dark accessibility-large text. The action must open idle practice setup. Switch to assessment (1200), back to practice (saved 25) and reopen the ordinary Home entry. Confirm no automatic playback, restored volume, consent or default changes. Keep the silent two-practice negative case.

#### Home practice paths

Run both language cases in `NavigationLayoutTests/testHomePathsEnglish` and `NavigationLayoutTests/testHomePathsChinese` on isolated phone and tablet simulators. Repeat with dark appearance and accessibility-large text. Verify the ten-question suggestion, A4 entry and listening, humming and rhythm groups. Open every destination without starting a trial, playback or capture. Return once and check the original link remains reachable. Switch to Training and back to check scroll position. Retain the Training route sweep and goal, recent activity and silent piano regressions. Inspect wrapping, touch targets and heading order. Check actual spoken focus and back navigation separately with VoiceOver on a device.

#### Practice completion and the last pair

Run `PitchLabTests/PracticeFinishTests` and the silent Direction cases above. Check that the whole score precedes the separately headed last pair in both languages. The optional comfortable-range humming cue follows the actual last pair even on an incorrect response. It must be absent during practice, unscored continuation, early exit, invalid rounds and assessments. Include `PracticePauseUITests/testPausedPracticeContinuesAfterRelaunchWithoutSavingScore`. No microphone, playback or save is triggered by the cue. Check large text and both appearances on disposable iPhone and iPad simulators. On a separately authorized device with VoiceOver, verify a single focus move to the completion heading and no refocus after expanding the review or returning to the app.

#### Interpreting practice timing results

- In both Simplified Chinese and English, compare the summary with the **same** 700-cent, 5/10 practice record after relaunch. Compare each displayed value within that run. Simulator scheduling and automated taps vary between runs, so a fixed response time would be misleading.
- In the English run, filter History to Assessment and check that the practice record disappears. Reset the filters and confirm the record returns. Cancel the CSV export in Files, scroll back to the mode filter if needed, then select Practice. Cancel filtered Markdown and JSON exports in turn. After each cancellation, wait for the picker to close and confirm the 5/10 record remains. This exercises cancellation without saving a file.
- For a deterministic check, run `PitchLabTests/DirectionPracticeTimingTests`. The first response takes 900 ms from the final playback completion. Across all ten responses the unrounded mean is 247.5 ms and the median is 200.5 ms. Expect 248 ms and 201 ms on display. Reject incomplete, extra or invalid observations. These figures describe the synthetic fixture only.

### Device practice conditions

Run `PitchLabTests/PracticePlaybackTests`, `PitchLabTests/PracticeDetailFolderTests`, `PitchLabTests/HistorySyncTests`, `PitchLabTests/HistoryReportTests` and `PitchLabTests/DirectionExchangeTests` with synthetic data. Check matching conditions across relaunch, interrupted retries, missing attempts, adjacent volume values, invalid profiles, legacy detail readability, import isolation and clearing. Check generated reference endpoints at every difficulty. At 1200 cents, pairs of 110 → 220 Hz and 880 → 440 Hz retain readable details but must fail comparison. A round completed during iCloud setup must lack conditions even if setup later fails. After a failed setup, new offline rounds can again save details. Check that the clear confirmation covers both answers and playback conditions. The synthetic PCM peak check exercises the renderer in memory. Silent UI runs supply no playback evidence and cannot validate hardware output.

### Default practice difficulty

On a disposable Debug iPhone and iPad simulator, select `PitchLabTests/DirectionSetupTests` and `PitchLabUITests/DirectionDefaultTests` with one worker. Repeat the UI checks in dark appearance with large accessibility text. Each launch must show the matching silent marker. Never start a round in these checks.

In English and Simplified Chinese, open Training → Pitch Direction. Verify the initial 1200 cents. Set 700 in Settings, return to Training and choose 25 manually. Switch to Assessment, check 1200 and select 400. Return to Practice and expect 700. Relaunch and open Pitch Direction from Home to confirm 700 remains selected. Check the picker label, value and selected interval on both screen sizes. Unit tests also cover invalid preferences and prepared rounds.

### Pitch Direction practice goal

On disposable signed-out Debug iPhone and iPad simulators, run one at a time with these test selections. Repeat UI checks in dark appearance with large text. Require the matching silent UUID before interaction. Do not run the entire UI suite for silent checks.

- `PitchLabTests/DirectionPracticeGoalTests` and `PitchLabTests/HistorySyncTests/homeGoalDoesNotRetainAnotherAccountsPractice()` cover target boundaries, non-preset values, empty and assessment-only history, the latest practice, and withholding results through errors, relaunch and synthetic account changes.
- `PitchLabUITests/PracticeGoalTests` checks the English and Chinese Home prompt for 9 of 10 at 90%. Change the goal to 80%, check 8 of 10 on Home and after relaunch. No round starts in these tests.
- `PitchLabUITests/DirectionTests/testSilentPracticeReplayAndSummary` and `PitchLabUITests/DirectionTests/testSilentPracticeReplayAndSummaryEnglish` check the saved 700-cent, 5/10 practice against the default goal after relaunch. Check the completion date, readable score, localized single-round feedback and lack of an advancement suggestion. Confirm Home, Training, the default difficulty and lower Settings controls remain reachable.

### Recent sessions on Home

- Run `PitchLabTests/RecentActivityTests` with the history tests. Check cross-module ordering, equal completion times, a latest assessment outside the newest three, clear and deletion boundaries, and no stale rows when the scene or archive is unavailable. Count retained sessions, not displayed rows or trials. Unmeasurable vocal trials are distinct from misses.
- On disposable Debug simulators run both silent practice replay tests above and `PitchLabUITests/DirectionTests/testSilentAssessmentSummaryWithoutIndividualAnswers`. Check the Home labels and score after relaunch. A completed assessment in the recent list should appear only once.
- Run `PitchLabUITests/VocalTests/testControlSaveAndRelaunch` with its synthetic marker. Before moving to History, verify two saved sessions and a recent Control row with no assessment. Check both widths, languages, large text and dark appearance.

### Previous device practice on Home

- Run `PitchLabTests/PracticeComparisonTests`, `PitchLabTests/PracticePlaybackTests` and `PitchLabTests/HistorySyncTests`. Verify that a 10/10 latest practice still meets the goal while its nearest verified match shows 7/10. Check different intervals, one-step volume differences, missing, truncated, oversized and linked files, manual and account rows, timestamp ties including the 50th row, relaunch and detail deletion.
- After a synthetic read completes, accept 7/10 only for an active scene and current request. Cancel the lookup task between read and publication without sleeps. Reject the stale result after a newer completion, detail deletion or account transition, even if the same local pair becomes visible again. Verify that a fresh request still succeeds.
- Repeat the silent goal tests above and `PitchLabUITests/DirectionTests/testSilentPairOfPracticesHasNoPlaybackComparison`. Confirm two completed rounds survive relaunch and neither a previous score nor a suggestion appears. The silent player cannot supply playback evidence.
- Seed a disposable Debug simulator with synthetic, verified device practice details at 200 cents. At a 90% goal, scores of 9/10 and 10/10 should suggest 100 cents. Repeat at 10 cents and expect a suggestion to stay. At 200 cents replace the earlier score with 8/10 and expect both verdicts and a suggestion to repeat 200 cents. The two-point series should still expand. Check the English and Simplified Chinese labels, ordinary and large text, and that the default difficulty is unchanged. Do not grant comparison evidence to the silent player.
- Expand Recent accuracy on a disposable simulator. With six matching practices, confirm the newest five points appear in chronological order with dates, counts and percentages. Check that a different volume is skipped and missing conditions stop the search. After clearing details or leaving the active scene, no stale trend should remain. A two-point series should retain both points even if either misses the goal.
- For separately authorized playback acceptance, use an isolated local archive. Complete two practices at the same interval and app volume, with different scores. Check both counts against History in English and Simplified Chinese, on iPhone and iPad with dark appearance and large text. Check that both verified rounds show individual verdicts against the current goal. Change app volume and complete a third practice at that interval. Expect no previous score at the new volume. Clear only the disposable details and verify retained summary scores. No physical loudness equivalence is implied.

### Foreground Pitch Monitor

Use a fresh simulator per family. Run the core package tests, then select
`PitchLabTests/MonitorMailboxTests`, `PitchLabTests/MonitorAnalysisTests`,
`PitchLabTests/MonitorAudioRestorationTests` and `PitchLabUITests/MonitorTests`
on the Debug PitchLab scheme. Require actual passes with no skips. The UI
tests require a visible synthetic marker before tapping Start. Synthetic
denial stays off. Generated A4 passes through the bounded input queue and
analyzer. Choose C2 before starting. Check the independent A4 note value and sharp cue,
anchor save/use/forget, in-range feedback, accessible plot range, tab exit, explicit restart and stop. Do not use the full UI suite
for silent testing. It includes real reference playback.

Hardware is a separate release gate. With explicit authorization verify the
[session contract](apple/PITCH_MONITOR.md), system permission copy, first
grant, denial, revocation, route changes, interruption, no automatic resume,
input latency, memory, energy and recovery of reference playback. No real
audio, recording or user records belong in test fixtures.

### Native vocal practice

Use the marked synthetic input in `VocalTests/testSetupConsentIsPerRoundAndSurvivesOnlyWithSavedSummary` to check the initially off switch, opt-in, saving, a fresh round with no consent and the saved input rate after relaunch. Check replay rate replacement, absence from all four reports, malformed settings, deletion and legacy rows in `VocalIntegrationTests`. Older summaries must remain unchanged.

Use the foreground Monitor procedure plus `PitchLabTests/VocalIntegrationTests`
and `PitchLabUITests/VocalTests`. Run on fresh iPhone and iPad simulators.
Require the explicit Debug simulator marker before any Start tap. Generated
PCM and a silent reference clock cover control, cancellation, unmeasurable
silence, matching replay, slow-input interruption with delayed feedback,
concealed assessment and explicit local summary
save across relaunch. Verify the scrolled Monitor stop control is reachable.
Use only synthetic test directories. Never use a real account or microphone
for automated acceptance.

Before distribution, separately authorize physical checks of permission,
headphones, volume, actual reference duration, natural completion, route loss,
the post-playback guard, device latency and interruption during each phase.

### Native vocal reports

Run `PitchLabTests/VocalReportTests`, `PitchLabTests/VocalIntegrationTests` and the existing Direction history and exchange suites. On disposable iPhone and iPad simulators select `PitchLabUITests/VocalTests/testControlSaveAndRelaunch` and `PitchLabUITests/ManualSyncTests`. Verify the simulation marker, save two control sessions and relaunch. Open History → Vocal reports. Filter to Matching and check the empty state. Reset, filter to Pitch Control, choose Trial CSV, verify the two-session filename and cancel. Expand one row, request JSON, verify one session and open the system picker. Cancel without saving. No external Files provider, real microphone or user account is needed. Independently check the four encodings against synthetic data. Actual destination writes are outside automated acceptance.

Within the same synthetic report flow, check that Assessment excludes both saved control practices. Select Pitch Control and confirm Assessment remains selected with no export action. Clear filters and check All modes. Select Pitch Control and Practice for the two-session CSV preview. Check Mode and its selected value in English and Simplified Chinese, including large text. The synthetic unit cases also cover mixed feedback, completion dates, sessions with no measurable trials, contradictory filters and all four export encodings.

In that same synthetic test, open Delete summary on the expanded row after Files dismissal. Verify the exercise, completion time and permanent device-only scope. Cancel and check that two sessions remain. Confirm one deletion, check the new report count and verify it again after relaunch. From unfiltered History, cancel and then confirm deletion of the last summary. Verify the empty state and absence of the reports link. Exercise stale reviews, a blocked 51st save during export and explicit retry, equally scored sessions, changes outside the filter, unsupported fields and malformed files in the local store tests. After a stale write fails, check that the warning replaces cached rows without changing the newer file. Never use personal training data.

### Vocal mode filter regression

On iPhone in English and iPad in Simplified Chinese, repeat the report flow in dark appearance with Dynamic Type set to Accessibility Medium. After selecting Practice, scroll back toward the top until the expanded filter header is hittable. Collapse it and verify that the two-session preview is still available. Capture the selected mode before scrolling to the results. A row outside the loaded portion of a list is insufficient evidence that the selection is empty.

The simulator flow uses two saved control practices. Use `VocalReportTests.trainingModeIsIndependentOfFeedbackAndMeasurability` for positive assessment coverage. Its unassisted session has three unmeasurable trials. It must remain in Assessment with no success rate, while delayed matching stays in Practice. Check the mode and feedback values in JSON, session CSV, trial CSV and Markdown.

### Vocal measurability filter

Run the synthetic Control save and relaunch flow on iPhone in English and iPad in Simplified Chinese, in light appearance and dark appearance with Accessibility Medium text. With Practice and Pitch Control selected, choose None measurable. Verify the empty result and absent export action. Switch to All measurable and confirm the two-session trial CSV preview. Cancel without saving. In the unit suite, verify that a mixed assessment remains a single session with three trials, two measurable and one success in the selected reports. Clearing the measurement filter must restore the fully unmeasurable assessment with an absent rate.

### Early Direction termination

Run the full host package suite plus the Debug simulator case `PitchLabUITests/DirectionTests/testSilentAssessmentEarlyExitAndInterruption`. End after one answer and verify one valid pair with zero invalid. Repeat while waiting for Next and background the app. Confirm the same unscored counts with no option to resume. Send the app to the background while an answer is pending and verify one invalid pair without an answer or score. Neither assessment should enter History. Check failed playback, cancellation, repeated callbacks, a practice retry and normal completion with `DirectionRoundTests`. Hardware interruptions remain separate.

### Current vocal response details

With a disposable Debug simulator and the synthetic marker, run `VocalIntegrationTests` and `VocalTests`. Expand the Chinese silent Control result and check the unavailable start pitch. Check that a stopped attempt has no details. Expand the English delayed result and inspect the initial error, in-range fraction, qualification time and change in error. Unassisted Matching must withhold every disclosure through the third response and reveal all three only on completion. Verify the saved summary and History still exclude these extra fields. Validate actual input and listening separately on authorized hardware.

Check that tiny signed response errors display as 0.0 cents in both languages. Match Web display precision without rounding inputs to the scoring functions.

### Apple Pitch Direction page titles

Run `PitchLabUITests/DirectionTitleTests` on disposable Debug simulators at compact and regular widths. Check both languages in light appearance and again in dark appearance with accessibility text. Open Pitch Direction from Home and Import Pitch Direction from Settings. Verify one readable title per page, below the regular iPad tab capsule or in the native navigation bar at compact widths. Inspect the attachments for clipping and overlap. No playback, file selection or import is needed.

## Adaptive pitch practice

Reproduce [both synthetic reports](ADAPTIVE_PRACTICE.md) and run `bun test tests/adaptive.test.ts` for exhaustive stopping, boundary precedence and stimulus checks. Run `bun run test:e2e e2e/adaptive.spec.ts` across all three engines. Check keyboard focus, both languages and narrow layouts. The first pair requires a gesture. No answer cue appears before responding. Verify the rule gives a next practice suggestion only on a complete 16-answer run without three blocks. Interrupt playback, change volume, leave the route, suspend audio or hide the page. No stale response, retry or suggestion should survive. Check local History and comparison exports before and after rolling back the bundle with synthetic fixtures. No adaptive entry or microphone request is expected.

## Guided note identification

Run `bun test tests/guided-notes.test.ts` and `bun run test:e2e e2e/guided-notes.spec.ts`. Check all octave-four previews, concealed prompts, C4 timing, replay identity, duplicate responses, volume changes, suspension, page changes and late unlock. Inspect the accessible question tree across all assessment prompts. Confirm previews and current answers are unavailable during playback. In practice, show the answer after each submission. In assessment, withhold it until all responses are in.

For a constant valid answer, expect exactly 4/8 or 4/12 in practice and 8/16 or 8/24 in assessment. Confirm per-target errors match mistaken choices. Check interruption leaves no score, the separate exercise database and legacy exports stay untouched, and rollback preserves synthetic records. Check both languages, keyboard focus after preview and playback, 320 px wrapping, desktop enlarged text and reload after a failed route import. Muted synthetic automation cannot establish audibility or perceived loudness.

Also run `bun run test:e2e -g "immediate Back"` on all three engines. Activate a link and request Back in the same browser task. Check the destination URL was reached and the original URL restored. Do not wait for the destination screen to paint. In guided notes, start with a pending audio unlock, navigate away and back, then release it. There must be no sound scheduled and the form must require a new gesture. In local comparisons, leave with a pending clear. On return the confirmation must be absent, access must be off and both synthetic records must remain intact after granting access again.

## Pitch distance practice

Run `bun test tests/relative-distance.test.ts` for all 32 proposed offline prompts and synthetic shortcut checks. The starting and ending combinations each balance, but recognizing the first pair alone solves every prompt. Keep assessment disabled. Run `bun run test:e2e e2e/relative-distance.spec.ts e2e/relative-recovery.spec.ts e2e/guided-notes.spec.ts` in the three engines to exercise the shared muted capture fixture. Verify the longer pause between pairs, two exact replays, concealed answers, immediate feedback for both orders, no score, no record writes, stop, navigation, background and volume interruption. Check keyboard navigation in both languages. Recheck legacy exports when rolling back.

## Beat practice

Run `bun test tests/beat.test.ts tests/relative-distance.test.ts tests/audio-engine.test.ts tests/tone-schedule.test.ts`. Check all 40,320 indexed shuffles and 70 equally weighted orders. Exercise both silent tails, malformed deadlines and floating-point collapse at both clock anchors. Compare legacy timing and volume without a deadline.

Run `bun run test:e2e e2e/beat.spec.ts` in all three engines alongside the full regression. Inspect the muted scheduled gain, onset and stop times for every question and replay. Check keyboard focus, held Enter and Space, normalized accessible snapshots, no diagram before response, both answers, replay limits, no totals or writes and a fresh gesture after interruption. Include cancellation during the silent tail, a stale unlock after immediate Back, timeout, suspension, volume changes, page exit, small-screen Chinese, English, lazy-load recovery and rollback. Verify the pitch-distance flow and guided-note fixture after shared changes.

The initial muted Firefox 159 prototype observed response readiness at 3,349.3 and 3,334.8 ms on its audio clock, 14.5 ms apart. A follow-up in the same cloud environment used six early–late–late–early blocks with a fresh page per play. For both alternatives the 12 observations ranged from 3,334.8 to 3,349.3 ms. Means were 3,344.0 ms for early and 3,341.3 ms for late. The difference changed sign between blocks. These are prototype observations under synthetic conditions. Check the actual screen separately. They do not establish timing equivalence, precision, physical latency or skill.

## Rhythm patterns

Run `bun test tests/patterns.test.ts tests/beat.test.ts tests/relative-distance.test.ts tests/audio-engine.test.ts tests/tone-schedule.test.ts`. Check the four [onset grids](WEB_SPEC_0.4-0.5.md#h2--rhythm-patterns), pulse envelopes, common six-second stop and rejection of malformed schedules. Enumerate all 40,320 shuffle paths. Expect each of 2,520 orders 16 times and two of each pairing in every order.

Run `bun run test:e2e e2e/patterns.spec.ts e2e/beat.spec.ts` in all three engines alongside the full regression. Check both languages, held keys, exact replay, neutral accessible controls, eight normal completions, answer-specific text and diagrams only after submission, no aggregate or writes, interruption during either pause, suspension, stale unlock, timeout, immediate Back and switching exercises. Recheck lazy-load recovery, narrow layouts and rollback with synthetic exports. Readiness logs sample the browser audio clock when the answer button becomes enabled. Callback, rendering and physical output times may vary. Never infer rhythm ability or device latency.

## Interval practice

Run `bun test tests/intervals.test.ts tests/relative-distance.test.ts tests/beat.test.ts tests/patterns.test.ts`. Verify the [G2 protocol](WEB_SPEC_0.4-0.5.md#g2--interval-practice) over all 48 and 72 cells, including signed ratios, category balance, start bounds, endpoint shortcuts, rejection of the middle option in two-choice practice, exact replay and no aggregate. Reject mismatched frequencies, descending pairs, exhausted randomness and mixed sets.

Run `bun run test:e2e e2e/intervals.spec.ts e2e/beat.spec.ts` on Chromium, Firefox and WebKit with the full regression. Check both sets on muted native audio clocks, neutral labels and keyboard order before submission, held keys, text and diagram after submission, replay exhaustion and unanswered counts. Check stop, page exit, background, volume changes, suspension, immediate Back and late unlock after timeout. Verify responsive Chinese and English, zoom, keyboard focus, failed chunk recovery and rollback with synthetic exports. Keep physical output and interruption checks pending until observed.

### Apple Files restore preview

On a fresh disposable simulator, follow the [synthetic picker setup](apple/DEVELOPMENT.md) and add `PitchLabPrefs.json`, a Web sync v1 backup with empty sessions and system, 44, 1200, true and 89 as its five settings. Run `FilesBackupUITests/testBackupSettingsDiffCancelConfirmAndRepeat` first. Check 35% to 44%, the listening warning, unchanged difficulty, 90% to 89%, cancellation, the settings-only receipt and no action on repeat. Check large text and both languages. Verify Apple and mixed Web restores name their separate History destinations and preserve the trial grant. Run FilesBackupTests for stale settings, no changes, duplicate IDs and rollback. Never use personal files or a cloud provider.
