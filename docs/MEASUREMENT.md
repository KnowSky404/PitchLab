# Training measurement and data contract

Version 1 describes educational measurements only.

## Principles

Separate practice, assessment and free exploration. Compare only equivalent conditions (protocol version, stimulus, interval/notes, mode, playback policy, feedback, device and capture configuration where relevant). Never combine scores from different difficulties without stratification. Report sample counts and missing/invalid data. Preserve raw numeric precision internally.

Pitch direction: accuracy = correct / valid answered trials; report omissions separately. A two-choice random guess baseline is 50%. A 20-trial score is descriptive, not a precise discrimination threshold. A threshold requires a dedicated repeatable adaptive or psychometric protocol and uncertainty estimate; defer until validated.

## Pitch Direction v1

The protocol ID is `pitch-direction`. Both modes support 1200, 700, 400, 200, 100, 50, 25 and 10 cents. Each assessment has 20 pairs with 10 increases and 10 decreases, no replay and final feedback only. Practice uses 10 balanced pairs, exact replay and immediate feedback. The assessment starts at 1200 cents on mode selection and allows an explicit preset before starting.

Each pair uses two 400 ms sine tones with a 200 ms gap. Both have a 12 ms linear attack, 25 ms release and fixed peak gain of 0.16 multiplied by master volume / 100 (default 35%). The reference is A4 = 440 Hz. Equal gain does not imply equal perceived loudness. Gain describes the browser signal. Speakers, system volume and environment are neither controlled nor recorded.

For difference d cents and r = 2^(d/1200), draw the reference log-uniformly on [minHz × r, maxHz / r], independently of direction. Bounds default to 110–880 Hz and are configurable at protocol construction. Reject ranges without a shared interval. Apply the signed transposition to form the second tone. Fisher–Yates shuffles signs with Web Crypto draws. Only tests supply deterministic randomness. Determine correctness from the two actual frequencies.

## Records and timing

- IndexedDB database `pitchlab` version 2 has a session store keyed by sessionId and a settings store added in migration 2. Session schema 1 includes appVersion, module, protocol (including mode, version, tuning, timing, policies and difficulty), volume, gain, optional volumeChange, ISO timestamps, status, durationMs, trials and summary.
- Each attempted trial stores trialId, order, firstHz, secondHz, signedCents, response, correct, responseTimeMs, replayCount, valid and reason. A pending stimulus is invalid until playback finishes. Missing response, correctness and time are null. The denominator includes only valid answers. Empty denominators produce null. Omissions are planned trials minus valid answers, including unstarted and invalid trials. Invalid counts and omissions can overlap.
- Elapsed session time uses performance.now() from start through termination, including replay, thinking and between-trial time. Dashboard time includes partial work up to the last saved checkpoint. Response time starts at the last playback completion callback and ends on answer. Mean and median use valid responses. Output and input latency are uncalibrated.
- Starting playback, playback completion and responses checkpoint incomplete sessions. Abrupt closure can leave a checkpoint without an end timestamp. Navigation, hiding the tab, explicit exit or volume change abandons the group. Cancelling playback or losing audio invalidates the group. Only fully answered groups complete. Changing volume records the new value and elapsed time, then ends the session.
- Validation checks schema, protocol, ordering, bounds, signed intervals and response consistency. Totals are recomputed when reading. Malformed rows are excluded with a warning. User-initiated JSON exports have exportVersion 1, schemaVersion 1, exportedAt, skipped count and all readable sessions. No identifying device data or raw audio is collected.

## Trends and recommendations

Only completed sessions with identical protocol fields, master volume and gain share a trend. Show up to five points per group, starting at two observations. Suggest the next smaller preset when both most recent comparable practice sessions reach the user-selected goal (default 90%, or 9/10). This is an adjustable educational heuristic. It never upgrades a session automatically or estimates a threshold.

## Future vocal measurement requirements

Vocal matching: error = 1200 * log2(F0 / target). Positive means high, negative means low. Mean absolute error uses absolute values of valid voiced frames, preferably time-weighted for variable frame intervals. Never count silence as correct; report valid-voiced coverage, and explicitly mark insufficient coverage. Octave errors remain visible. Report stability (e.g. standard deviation of cents in a specified valid hold window) separately from closeness to target.

Define initial error over the first qualified stable voiced window; time to target from first valid voiced onset until the first qualifying hold starts (report hold confirmation separately). Set gap/coverage rules and minimum confidence in the protocol; incomplete holds and no valid voice are unsuccessful or unmeasurable as appropriate, not zero-error successes.

Future vocal records should retain detector version, sample rate, frame and hop duration, confidence and coverage rules, tolerances, hold times and relevant effective capture settings. Optional derived traces require explicit user choice. Keep identifiers and raw audio out of storage. CSV and Markdown reports must preserve missing values and comparability.
