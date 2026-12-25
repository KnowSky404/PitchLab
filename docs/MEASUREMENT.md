# Training measurement and data contract

Version 1 describes educational measurements only.

## Cross-platform scope

The [v1 music fixtures](../shared/test-vectors/README.md) define conversion, spelling, rounding, target-relative cents and numerical tolerances. Fixture versions are independent of exercise versions. Web session schemas, protocol IDs, scoring and exports remain unchanged. Implementations must preserve conditions and missing values before comparing future records.

Apple Tone Explorer now matches Web free listening with an 820 ms sine at the selected pitch, a 12 ms attack, 35 ms release and peak amplitude 0.16 times the level (initially 35% on Apple). This replaces the earlier two-second Apple audition without changing any training protocol. Neither produces a trial or session. Mathematical agreement cannot establish equal loudness, playback timing or device capture accuracy. Both clients implement Pitch Direction v1. The IndexedDB and vocal sections describe Web only.

## Principles

Separate practice, assessment and free exploration. Compare only equivalent conditions (protocol version, stimulus, interval/notes, mode, playback policy, feedback, device and capture configuration where relevant). Never combine scores from different difficulties without stratification. Report sample counts and missing/invalid data. Preserve raw numeric precision internally.

Pitch direction: accuracy = correct / valid answered trials; report omissions separately. A two-choice random guess baseline is 50%. A 20-trial score is descriptive, not a precise discrimination threshold. A threshold requires a dedicated repeatable adaptive or psychometric protocol and uncertainty estimate; defer until validated.

## Pitch Direction v1

The protocol ID is `pitch-direction`. Both modes support 1200, 700, 400, 200, 100, 50, 25 and 10 cents. Each assessment has 20 pairs with 10 increases and 10 decreases, no replay and final feedback only. Practice uses 10 balanced pairs, exact replay and immediate feedback. The assessment starts at 1200 cents on mode selection and allows an explicit preset before starting.

Each pair uses two 400 ms sine tones with a 200 ms gap. Both have a 12 ms linear attack, 25 ms release and fixed peak gain of 0.16 multiplied by master volume / 100 (default 35%). The reference is A4 = 440 Hz. Equal gain does not imply equal perceived loudness. Gain describes the generated signal. Speakers, system volume and environment are neither controlled nor recorded.

For difference d cents and r = 2^(d/1200), draw the reference log-uniformly on [minHz × r, maxHz / r], independently of direction. Bounds default to 110–880 Hz and are configurable at protocol construction. Reject ranges without a shared interval. Apply the signed transposition to form the second tone. Fisher–Yates shuffles signs with Web Crypto or Swift system randomness. Only tests supply deterministic randomness. Determine correctness from the two actual frequencies.

[Pitch Direction exchange](DIRECTION_EXCHANGE.md) keeps completed Web trials intact and Apple score-only entries distinct. Do not infer timing or trial outcomes from a summary or pool results across sources.

### Native round lifecycle

Apple renders both tones and the gap into one 48 kHz mono buffer. A matching successful playback callback starts the response clock. Practice replay resets it and uses the original pair. Stopping playback or leaving the foreground before answering disables answers and requires an explicit retry in practice. Assessment ends without a score to preserve one listen. Interrupted or unplayed pairs never count as errors. Navigation away or a reference level change ends the round. Only a fully answered round shows accuracy and mean response time. Native History persists completed rounds only. Schema 1 contains a stable UUID, UTC completion time in Unix milliseconds, mode, interval in cents and number correct. Mode implies 10 or 20 answered pairs. Practice and assessment remain distinct. No per-trial data, preferences, response times, account IDs, raw audio or Web records enter the summary. [Manual sync](apple/MANUAL_SYNC.md) carries only these immutable Apple summaries. Native trends and standalone session exports remain planned.

## Web records and timing

- IndexedDB database `pitchlab` (originally version 2, now 3) has a session store keyed by sessionId and a settings store added in migration 2. Session schema 1 includes appVersion, module, protocol (including mode, version, tuning, timing, policies and difficulty), volume, gain, optional volumeChange, ISO timestamps, status, durationMs, trials and summary.
- Each attempted trial stores trialId, order, firstHz, secondHz, signedCents, response, correct, responseTimeMs, replayCount, valid and reason. A pending stimulus is invalid until playback finishes. Missing response, correctness and time are null. The denominator includes only valid answers. Empty denominators produce null. Omissions are planned trials minus valid answers, including unstarted and invalid trials. Invalid counts and omissions can overlap.
- Elapsed session time uses performance.now() from start through termination, including replay, thinking and between-trial time. Dashboard time includes partial work up to the last saved checkpoint. Response time starts at the last playback completion callback and ends on answer. Mean and median use valid responses. Output and input latency are uncalibrated.
- Starting playback, playback completion and responses checkpoint incomplete sessions. Abrupt closure can leave a checkpoint without an end timestamp. Navigation, hiding the tab, explicit exit or volume change abandons the group. Cancelling playback or losing audio invalidates the group. Only fully answered groups complete. Changing volume records the new value and elapsed time, then ends the session.
- Validation checks schema, protocol, ordering, bounds, signed intervals and response consistency. Totals are recomputed when reading. Malformed rows are excluded with a warning. Direction-only JSON exports have exportVersion 1, schemaVersion 1, exportedAt, skipped count and all readable sessions. No identifying device data or raw audio is collected.

### Pitch Direction feedback in Web history

Only completed assessments show scores and trial details in History and recent activity. Incomplete, abandoned and invalid assessments show status, answered count against the planned count, valid, invalid and missing counts, and elapsed time. Practice keeps immediate feedback.

For these unfinished assessments the session CSV leaves correct count and accuracy blank. The trial CSV keeps each attempted row and leaves both frequencies, signed cents, response and correctness blank. Blank scores do not count as zero. Markdown includes these sessions and attempts in its totals and excludes them from scored groups. Single, filtered and full JSON backups retain the original records for restoration. Treat backups as private because they include the selected records’ original trial data.

## Trends and recommendations

Only completed sessions with identical protocol fields, master volume and gain share a trend. Show up to five points per group, starting at two observations. Suggest the next smaller preset when both most recent comparable practice sessions reach the user-selected goal (default 90%, or 9/10). At the smallest preset (10 cents), acknowledge both successes and recommend staying at that interval without reporting an advance. This is an adjustable educational heuristic. It never upgrades a session automatically or estimates a threshold.

## Vocal protocols v1

Free exploration has no trials or score. A monitor anchor requires at least 14 reliable readings among the last 15, spanning at most 45 cents. Save the eighth sorted valid estimate, rounded to 0.01 Hz, only on request. This local preference can be forgotten. A4 is 440 Hz. Notes use twelve equal semitones per octave. The monitor shows signed cents to the nearest note independently from cents to an explicit target or the first voiced point in the buffer.

Both exercise protocols use YIN v1 at the AudioContext rate with 64 ms frames and 40 ms hops rounded to samples. Each estimate is timestamped at frame end in rounded milliseconds from response start. Valid estimates have RMS ≥ 0.003, peak below 0.999, F0 in 60–1050 Hz and quality (1 minus normalized difference) ≥ 0.87. No smoothing, folding or zero substitution. The detector and rules objects serialize the thresholds. Unknown protocol variants are rejected.

Each response runs for 5000 ms including onset delay. End at the first frame at or beyond the timeout, excluding that frame. A valid frame contributes from its timestamp until the next frame or response end. Intervals above 60 ms contribute only 40 ms and break continuity. Null frames end runs immediately. Initial latency remains uncovered. Valid duration is the sum of weights and coverage divides by 5000. Frames counts valid observations. Below 40% coverage, classify as unmeasurable, even if a short hold exists. A response without voice has zero duration and no error statistics. Population SD in cents uses all valid response time, so intentional movement increases it. Weighted medians take the first sorted value reaching half the total weight.

### vocal-control

One guided trial with no playback. Split into ten 500 ms bins. Use a weighted median of cents relative to 440 Hz when at least 150 ms of a bin is voiced. Start and end use the first and last available medians within their respective outer two bins. Report starting Hz and end minus start. The turning point is the mean of the available two central medians. Report its difference from start for arches and dips.

A rise/fall requires 80 cents in the requested direction. An arch/dip requires the center at least 80 cents above/below both ends. Steady requires SD ≤ 35 cents. Consistency is the fraction of adjacent measurable bin pairs moving as requested with at most 10 cents reversal, or within 35 cents for steady. Exclude the pair crossing the turn. Require endpoints, four usable pairs, a midpoint for turns and minimum coverage. Missing prerequisites are unmeasurable. Success requires the direction or steady criterion and consistency ≥ 65%. These are educational heuristics.

### vocal-matching

Select one note or frequency, saved anchor, a uniform draw from up to 32 listed frequencies or a log-uniform draw inside user bounds. Use independent Web Crypto draws with replacement. Store actual targets. A single target defines a one-point region. Use an 820 ms sine with 12 ms attack and 35 ms release at 0.16 × master volume / 100. Capture must be ready before playback. Start a fresh window 350 ms after oscillator completion. No algorithm can guarantee acoustic isolation. Use headphones.

Guided practice shows live pitch and permits one identical replay that discards the partial response and resets timing. Delayed practice shows the single result after timeout. Unassisted assessment runs three trials without replay, hints, pitch-dependent timing, graphs or live scores. Only an empty incomplete record is persisted until termination. The protocol fixes the response sequence, not perceived level, device latency or listening environment. The default tolerance is ±100 cents, with 50, 25 and 10 available. Stable hold options are 500, 1000 (default) or 2000 ms. They are adjustable exercises, not singing standards.

- Signed error is 1200 × log2(F0 / target Hz). Positive means sharp. Absolute error ignores sign. MAE, median absolute error and root mean squared error use voiced time weights. In-tune fraction is valid time with absolute error ≤ tolerance divided by valid time.
- A stable window is contiguous and spans ≤ 45 cents peak to peak. For each possible start, take the shortest such window covering 240 ms if available. Initial and final signed errors are the weighted medians of the first and last qualifying windows. Without stability those fields remain null, even on a measurable miss.
- Longest hold is the longest stable run entirely inside tolerance. Entry is the first in-range instant. Qualification is the first such stable run start plus required hold time. Both times are relative to first valid onset and null when absent. A measurable trial succeeds on qualification and otherwise fails. Drifting out later affects final error and does not erase a hold.
- Reduction is initial absolute error minus final absolute error. Correction direction is the sign of final minus initial signed error. Count a successful correction only for a successful trial starting stably outside and ending stably inside. This measures a change and cannot establish intent. No correction percentage is inferred.

### History and analysis

Completed trials include all timed responses, including unmeasurable ones. Measurable equals successes plus failures. Success rate divides successes by measurable, null for zero. An invalid or abandoned run flags the interrupted trial separately. Missing counts all planned responses without a timed result, including that interruption. A crash can leave an incomplete marker. Only complete sessions enter trends. Raw trial results remain inspectable.

Group by exact protocol, volume, effective capture, test conditions and replay counts. Display trial means of available measurable errors, SD and qualification times, coverage across timed responses, and counts. Reports give minimum, upper median and maximum of trial statistics with contributing n. Guided and unassisted counts appear separately side by side only at identical targets and matching configuration, volume, conditions and capture, excluding replays. Different trial counts, practice effects and missing condition descriptions limit inference. Never infer a diagnosis or improvement from these descriptive comparisons.
