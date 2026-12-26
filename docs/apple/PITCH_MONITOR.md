# Native Pitch Monitor

Open Training → Pitch Monitor on iPhone or iPad. Start requests foreground microphone access. If a system prompt interrupts setup, start again explicitly after returning. Denial leaves input off. Stop, navigating away, inactivity, audio interruption, input loss, route or format changes end monitoring. Hum at a comfortable pitch and rest if uncomfortable.

The first channel enters a bounded 32,768-sample mailbox. The tap never waits for the analysis consumer. Gaps, overflow, contention and stalled input fail closed. A serial actor splits batches into at most 4,096 samples before YIN analysis. Only the worker starts the assembler. It publishes bounded immutable readings and trace points. The foreground controller checks the grant token and applies the latest target to each snapshot. No PCM files, scores, history, trace export, sync or background input. No monitor signal is played back. The capture lease drains existing playback and restores the prior audio configuration on exit where possible.

Choose a note from C2 through B♭5 (MIDI 36–82, displayed using sharps) or enter an optional 65–1000 Hz target with ±10, 25, 50 or 100 cents tolerance. The plot is relative to the target or the first voiced point in the last five seconds. The accessible caption exposes the cents span, reference, time window and voiced range. Nearest-note deviation is independent. Saving a comfortable anchor stores only a local frequency preference. Forget clears it and the current target.

## Measurement contract

[PitchLabCore](../../apps/apple/Packages/PitchLabCore) accepts one complete mono
Float32 PCM frame per call. The reusable Swift detector aligns with the fixed
default [Web YIN v1](../../src/audio/yin.ts) profile, not its configurable analysis
ranges. The current native admission range is 16–96 kHz; reject unsupported formats
without allocation or an implicit sample-rate conversion.

- Analysis frame: 64 ms; recommended hop: 40 ms; each independently rounded to
  native-rate samples. The capture session owns frame assembly and frame-end
  timestamps. There is no smoothing.
- Valid estimates use 60–1050 Hz, RMS at least 0.003, peak below 0.999 and YIN
  confidence at least 0.87. The detector averages PCM into shorter scratch
  vectors before computing the normalized difference, then refines the period
  and checks fractional residuals at the original sample rate to avoid an
  artificial lower-octave estimate.
- Wrong-size frames throw an input error; silence, clipping, non-finite values,
  low quality and out-of-band readings yield no pitch and zero confidence.
  In addition to Web's full decimation buckets, native validates the possible
  trailing partial bucket for non-finite values and clipping because it can be
  used during interpolation. RMS is not a calibrated loudness measure.
- Scratch buffers are reused. The capture owner must serialize analysis,
  manage frame backpressure away from the real-time callback, and reset the
  stream on format changes or gaps. No analysis output is persisted by this API.

## Verification and next slice

Host Swift tests mirror default Web synthetic sine, harmonic, octave and phase
benchmarks and add explicit native malformed-input and buffer-reuse checks. The
10-cent clean-frame and 30-cent moving-frame limits apply only to the stated
synthetic fixtures; passing does not establish microphone accuracy, calibrated
latency, streaming throughput or hardware acceptance.

## Session and hardware validation

The anchor candidate follows the Web rule: at least 14 voiced
points among the last 15, at most 45 cents across them, the eighth sorted voiced
value within 65–1000 Hz, rounded to 0.01 Hz. Only explicit Save persists it.

Lifecycle requirements:

| Event                                                                           | Adapter responsibility                                                                                                                                                                                                                        |
| ------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Explicit Start on visible foreground Monitor                                    | Dispatch the returned permission command through the system API. Never request in a view initializer or on launch. Describe foreground, device-only analysis and no recording.                                                                |
| Permission granted for the current token                                        | Use the returned start command to establish the actual input format and activate exactly one foreground session. Keep the mic off during playback-only use; never route microphone audio to output.                                           |
| PCM callback                                                                    | Copy only bounded chunks to a serial analysis owner; never call analysis, block waiting, or access views on the real-time audio callback. If any chunk is lost, invalidate the current source rather than bridge the gap.                     |
| Stop, leaving Monitor, scene becoming inactive, interruption, route/format loss | Cancel pending start, remove the tap, stop engine, deactivate the owned session, and drop queued samples for that token. A source receiving Stop before an asynchronously dispatched Start must never activate. Do not auto-restart.          |
| High-level rendering                                                            | Present separate idle/request/denied/interrupted/no-signal states with accessible text, not just color. Publish only bounded value snapshots, never raw PCM. Keep capture outside scoring, history, exports and sync.                         |
| Validation                                                                      | Use a fake source to cover reducer commands and UI state before a separately authorized physical mic test. Verify permission failure, route loss, background and audio interruption stop the actual engine; measure input latency separately. |

## Vocal exercises

Training → Pitch Control offers one guided five-second response, with no reference. Choose up, down, up then down, down then up or steady. Two-way glides reverse halfway. Training → Vocal Pitch Matching supports a single note or frequency, the saved anchor, a list of 1–32 frequencies or a log-uniform region. Choose only a comfortable range and wear headphones. Before playing the 820 ms reference, start the input engine with a discard-only tap. After natural completion, wait 350 ms before installing a fresh input tap. A guard cannot guarantee acoustic isolation. A failed reference, interruption, navigation or volume change cancels the exercise.

Guided matching allows one replay of the same target and discards the partial response. Delayed feedback runs once. Unassisted assessment runs three independent draws and hides live feedback, replay and intermediate scores. All modes apply [vocal v1](../MEASUREMENT.md#vocal-protocols-v1) at rounded frame ends, excluding the first frame at or after 5000 ms. Low coverage is unmeasurable. Cancel without scoring on a two-second input stall, a response still waiting for samples or analysis at seven seconds, or foreground loss before final confirmation. Timing and acoustic performance still require physical-device checks.

Only a separate save action after completion persists a result. History shows the 50 most recently saved summaries when no Direction filters are active. Saving the same session twice is idempotent. Delete a single summary after confirmation. The separate versioned Application Support file is excluded from backup, Direction analytics, reports, shared archives and private CloudKit. The summary stores the motion or policy, completion information, scores and selected metrics including actual matching targets. It never contains audio, credentials or account metadata. Pitch traces are excluded by default. [Vocal reports](WEB_PARITY.md#saved-vocal-reports) require a separate explicit export. There is no automatic Web history migration.

## Unfinished vocal exercises

For one new Control or Matching session, enable **Keep progress if this exercise ends early**. It starts off and resets on Start, navigation or scene loss. It is independent of microphone permission, temporary traces, completed summary saves and Direction checkpoints. Monitor never writes a checkpoint.

Like [Web VocalRun](../../src/audio/vocalRun.ts), the app records a start only after input opens. Permission denial and startup failure before input readiness create nothing. A replay or intermediate assessment trial never publishes another marker. Abrupt exit can leave only the start, with final progress unknown. Stop, navigation, volume change and backgrounding mark abandonment. Foreground source failures after opening mark invalidity. If an audio callback observes app inactivity before the scene callback, foreground loss takes precedence. Both terminal states retain the exercise or feedback policy, ID, start time, last known stage, whole elapsed seconds and number of finished responses. A finished response means its window ended, regardless of measurability. As on Web, duration includes at least five seconds per finished response. The native log uses whole seconds and rejects a shorter duration. No partial score is calculated for History. The marker is removed on confirmed completion even if the user never saves a summary.

Open unfiltered **History → Unfinished vocal exercises** to review or confirm deletion. Each write compares the prior row and published file, stages protected bytes in the same backup-excluded directory and verifies publication. A failed write may leave an earlier marker. Checkpoints and completed summaries are independent files without a joint transaction. A changed or removed marker cannot authorize a new insertion at shutdown. Invalid, linked, duplicate, oversized or unknown-version published content blocks changes. A full log (32 rows, 4 KiB) refuses new entries without evicting any. Delete an entry to free a slot.

There is no continuation, raw recording, pitch trace, target, note, answer, per-trial timing, export, sync, analytics or goal credit in this log. Web retains richer stopped trial records. The native marker is deliberately insufficient to reconstruct them. Verify with synthetic denial, input stall, background loss during the second assessment trial, a fresh launch, cancel and confirm deletion, and a completed round. Check hardware behavior separately.

## Local setup evidence

After a completed response, **Include this round’s setup** is off by default. Enable it before saving to include the app volume, final input sample rate for each response, target source and the configured list or bounds when applicable. The app volume is a signal setting. It does not measure loudness or the device output level. Control has no target source or reference sound. Replaying a guided trial replaces the discarded input rate. There are no device names, environmental notes, raw samples or traces in this addition.

The choice is limited to one completed session and expires after a save attempt, scene loss, departure or another round. It never changes the current settings or collects data from prior rounds. The optional versioned field lives with the local summary and is deleted or evicted with it. Reports use a separate allowlist. No provider, CloudKit, account or Web archive fields change. Trials without a saved setup stay unknown. These fields alone cannot establish comparable training conditions.

Earlier readers can display the old portion of these summaries but refuse to rewrite unknown fields. Keep the local file and return to a compatible reader for edits. Malformed or mismatched evidence blocks writes. No automatic migration is required.

## Optional local pitch traces

Before starting Control or Matching, **Keep pitch traces for this round** is off. Enabling it allows the current round to keep only the final scored observations in memory. A guided replay replaces the first attempt. An interrupted or incomplete assessment cannot provide traces. No intermediate response is revealed. Scene loss, departure or another Start discards unsaved traces. After permission prompts, check the choice again.

After completion, **Save without traces** discards the temporary data. **Save summary and traces on this device** is a separate explicit decision. Setup consent remains independent. If the write fails, a new authorization cannot recover discarded traces. Check the local summary and retry without traces. Never use a recording or cloud service to test these paths.

In History, expand the saved vocal result to inspect up to three five-second plots. Each version 1 attachment holds at most 126 ordered observations per response, with millisecond offsets and optional frequencies. The control reference is the first reliable observation. Matching uses the trial target. Unvoiced observations and extended gaps interrupt the line. The file reader validates the saved score against the original observations and current native scoring implementation. A future scoring change must retain this reader. Traces may reveal a vocal range. They stay out of reports, provider payloads, Web archives and CloudKit.

The existing protected, backup-excluded file still allows 50 summaries and 256 KiB of non-trace data. Extras are bounded by the encoded traces and an overall 1.25 MiB ceiling. Deleting a summary or evicting the oldest row removes its saved traces. Previous readers may refuse large files and do not understand the new field. Keep the file intact and return to a compatible build before editing. There is no forced migration.

## Synthetic PCM-to-score integration

The offline Core test harness drives actual window assembly and pitch detection
with generated 16 kHz mono samples, then evaluates the completed five-second
response. It checks frame-end rounding, timeout exclusion, audible-input-free
generated tones, glide direction, broken holds and silence. The 64 ms leading
window is not counted as voiced response time. The test-only synthetic driver
does not invoke OS authorization, use an audio route or play a reference.
Exercise timing on physical input, clock anchoring to real playback, I/O
ownership and route cleanup still require dedicated device acceptance.
