# Product specification

The Web client includes Direction, Explorer and the v0.2 and v0.3 vocal foundation. Web also includes [two fixed comparisons](WEB_SPEC_0.4-0.5.md#d--fixed-comparisons-in-memory) with [optional local saving](EXERCISE_RECORDS.md) for completed blocks. [Adaptive pitch practice](ADAPTIVE_PRACTICE.md) adjusts gaps during a short session without recording or assessing the learner. [Guided note identification](WEB_SPEC_0.4-0.5.md#f--guided-note-identification) uses a C4 reference and shows results for a single completed practice or assessment block. [Pitch distance practice](WEB_SPEC_0.4-0.5.md#g1--pitch-distance-practice) compares two pairs and gives immediate feedback without an assessment. [Interval practice](WEB_SPEC_0.4-0.5.md#g2--interval-practice) asks learners to identify one rising pair from two or three possible distances. Feedback gives the name, semitones and cents without keeping a score. [Beat practice](WEB_SPEC_0.4-0.5.md#h1--beat-practice) asks whether a fifth pulse arrives early or late. It gives immediate feedback without measuring taps or keeping a score. [Rhythm patterns](WEB_SPEC_0.4-0.5.md#h2--rhythm-patterns) compares two groups of four pulses. After each answer, text and diagrams explain where each third pulse fell. Physical acceptance remains pending.

## Apple 0.1.0

The first native milestone covers iPhone and iPad. From Home or Training, open Tone Explorer, choose a note from C2 through B6, play or stop it and compare its MIDI number and frequency across octaves. Leaving the screen or backgrounding the app stops audio. Preferences cover language and reference level. Free exploration creates no history. Pitch Direction offers balanced practice and assessment with eight fixed differences. Practice supports exact replay and immediate feedback. Assessment gives one listen per pair and reports results only after completion. History lists completed rounds by date with mode, interval and score. [Pitch Direction exchange](DIRECTION_EXCHANGE.md) displays imported results in a separate section with source and detail level. Aborted attempts leave no entry. Default builds work offline. [Manual sync](apple/MANUAL_SYNC.md) transfers device-only scores via a dedicated secret Gist or HTTPS WebDAV file after preview and confirmation. A signed development build can offer opt-in private iCloud sync for new rounds. Foreground Pitch Monitor is opt-in and unscored. Pitch Control and Vocal Pitch Matching support the v1 exercises and explicit device-only summary saves with separate [local reports](apple/WEB_PARITY.md#saved-vocal-reports). Physical acceptance remains pending. The detailed module requirements below describe the Web client and longer-term product.

## Goals and non-goals

Build an accessible music practice tool for pitch discrimination, note learning and vocal pitch matching. The product must work for a learner with no note-name knowledge. Do not require absolute pitch, classify voice types, diagnose amusia, or promise a training outcome. Full songs, accounts and automatic synchronization are not initial requirements.

## Web training flow

Home offers a deliberate Play practice action for ten Direction trials with the saved practice interval. It discloses local saving, volume and interruption conditions. Training setup opens silently for interval or mode changes. Show up to three recent records and keep the latest completed assessment accessible even when older. Keep earlier practice evidence in the tip and Records. Separate full Web backup, filtered export, shared archive and local comparison operations. Settings groups appearance and language, audio, practice defaults, data and privacy, manual sync and About.

During an active round the global destinations give way to Back, Exit to Home and volume. A module keeps its own Stop or Cancel action. Browser Back and Forward never resume an exercise. Selecting a module, opening its report or retrying a failed page load cannot start audio or request a microphone. Voice setup shows the capture and storage policy before activation. Stop remains available while waiting for permission.

After completing Direction, review the current in-memory round even if local saving failed. The detail includes timing and the trial table. Repeat keeps the mode and interval and shows any changed volume before starting. Comparison results require discard confirmation before starting another block and fresh permission for any local record action. Practice-only blocks retain their own replay limits, stopping rules and restrictions on scoring and saving.

## P0 — Pitch Direction (v0.1)

- Generate a randomized pair of sequential tones; learner selects higher or lower relative to the first.
- Difficulty presets: 1200, 700, 400, 200, 100, 50, 25 and 10 cents. Start with large intervals; do not assume all users pass any preset.
- Use fixed tone duration, gap and waveform within a standard protocol. Draw both frequencies inside the configured bounds. Balance direction across a completed test and avoid systematically different first-tone distributions by direction.
- Use a moderate starting band (e.g. 110–880 Hz configurable); fixed gain initially, with separately labelled level-roving variants later. Equal digital gain is not equal perceived loudness.
- Practice: replay permitted, immediate correct answer and signed interval after response. Assessment: fixed trial count (default 20), no answer hints, standardized replay policy (default no replay), delayed feedback.
- Reselecting the current mode leaves its chosen interval unchanged. Switching modes loads the saved practice default or the 1200-cent assessment default.
- Explicit start, play, response, next and finish states. Do not enable answers during playback; rapid clicks must not cause overlap or double scoring. Changes to protocol start a new session.
- Store trial count, correct count, accuracy, response time, signed interval and condition metadata. Report unfinished or invalid trials separately.
- Acceptance: a novice can complete a 20-trial assessment with no music vocabulary; every answer is derived from actual generated frequencies; replay does not regenerate a trial; accuracy matches the persisted valid trials. A completed practice or assessment shows its score even if the final save fails. If the write fails, show the warning separately and keep the last stored checkpoint incomplete. Confirm the save when the transaction commits, even if refreshing history fails. Report that refresh error separately. Earlier attempts must never change the current round’s save status. If a write fails after in-app navigation, show one dismissible Pitch Direction warning on the destination page. Dismissing it must not change the score or save status. Leaving the page, reselecting or starting another round clears a visible warning.

## P0 — Tone Explorer (v0.1)

- Virtual chromatic keyboard with octave navigation, note names, optional fixed-do labels and Hz display.
- Default tuning A4=440 Hz in 12-tone equal temperament. Show C4=261.63 Hz and A4=440 Hz (rounded only for display).
- Tap/click/keyboard controls play a bounded, softly enveloped tone. Show the active note and frequency. Provide audio unlock and playback failure states.
- Acceptance: note frequencies match the domain conversion functions; octave navigation doubles/halves frequency for the same pitch class; no microphone or prior music knowledge is required.

## Local dashboard, history and settings (v0.1)

- The dashboard summarizes recorded time and completed sessions. Show the last assessment with its difficulty and sample count, recent activity, and comparable trends only when repeated observations exist. Keep recommendations configurable.
- History filters by module, mode, local date and difficulty. Show only progress for Pitch Direction assessments until completion, including abandoned and invalid attempts. Apply this rule to recent activity as well. Keep deletion available. Completed assessments and practice retain trial detail, response statistics and protocol conditions. Export all valid records on request.
- Settings control theme, volume, playback test, default practice difficulty, fixed-do labels and learning goal. Clearing local training data requires confirmation and preserves settings.

## Web assessment evidence (v0.4 slice)

History shows the accuracy and uncertainty of all selected completed Pitch Direction assessments under matching fixed conditions. Keep unfinished progress separate and hide the panel when no complete assessment matches. Preserve the existing trend, goal and export behavior. See the [Web specification and staged acceptance plan](WEB_SPEC_0.4-0.5.md).

## Web guided note identification (v0.5)

- Preview each named note without scoring. Choose E4/G4 or D4/F4/A4. Every question plays the labelled C4 reference before one hidden target.
- Practice offers two exact replays per question and immediate feedback. Assessment allows one listen and withholds feedback until completion.
- Show complete results by protocol, reference, set, octave, volume and mode in memory only. Never pool across chance levels. An interrupted block has no score.
- Unreferenced identification remains a proposal. If introduced, keep its results separate, optional for progression and free of clinical claims.

## Vocal monitoring and control (v0.2)

- Free monitor shows nearest note, signed nearest and optional target deviation, confidence and a five-second trace with gaps. Only the learner can save a comfortable anchor. It is a starting point for practice and implies no range or voice classification.
- Begin on a natural hum. Attempt a rise, fall, arch, dip or steady hold. Turn near the midpoint. Record direction, net and midpoint movement, consistency, coverage and dispersion. Display insufficient input separately.
- Use low effort. Stop for discomfort, fatigue, hoarseness or pain.

## Vocal Pitch Matching (v0.3)

- Play a target in a user-selected comfortable range, stop it, then measure voice. Default to sequential playback/capture to reduce reference leakage.
- Provide a free pitch monitor, directional glides, guided matching and no-visual-feedback assessment as separate modes.
- Display estimated F0, signed cents error and an optional pitch trajectory. For octave mistakes retain the actual error; do not silently fold it into a single pitch class.
- Ignore unvoiced/low-confidence frames, handle permission failures and allow explicit stop. Never treat missing measurements as zero error.
- Configurable tolerance and hold duration; initial practice target ±100 cents for 1 second is a product heuristic, not a clinical standard.
- Acceptance: known synthetic test signals pass detector benchmarks; raw microphone data stays local and is discarded by default; UI explains invalid input and releases tracks promptly; report initial error, final error, stability and time to target when measurable.

## Data and UX

- Local-first records and export (canonical JSON, CSV and Markdown), with explicit reset/delete. Export only on user action.
- The UI defaults to Simplified Chinese with an English option; responsive layout, keyboard controls, non-color feedback and readable chart labels.
- No public/private learner data is committed to Git. Real recordings are not required for the default workflow.
- Future features include scales, melody matching and effective vocal range measurement.

## Optional synchronization

The language preference survives reloads and stays on the device. Users can explicitly upload or pull validated training history and settings using either supported provider. Require separate confirmation for sending credentials and merging data. With default settings, another device must find the uploaded backup using the same GitHub account or WebDAV folder without typing a file name or Gist ID. Ambiguous matches require a choice. Preserve local-only use and reject conflicts. See [sync behavior](SYNC.md).

## Feedback and retention

Use one guided trial with optional restart, one delayed trial or three unassisted trials. The latter exposes only neutral timing cues before the end. Store a scoreless start marker. Save metrics locally and retain five-second F0 traces only on request. Filter by date range, status, module, mode, difficulty, protocol and feedback. Export comparable data with sample counts. See [measurement](MEASUREMENT.md) and [sync](SYNC.md).
