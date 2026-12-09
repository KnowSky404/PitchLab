# Training measurement and data contract

Status: proposed version 1. This is an educational measurement scheme, not a validated diagnostic instrument.

## Principles

Separate practice, assessment and free exploration. Compare only equivalent conditions (protocol version, stimulus, interval/notes, mode, playback policy, feedback, device and capture configuration where relevant). Never combine scores from different difficulties without stratification. Report sample counts and missing/invalid data. Preserve raw numeric precision internally.

Pitch direction: accuracy = correct / valid answered trials; report omissions separately. A 2-choice random guess baseline is 50%. A 20-trial score is descriptive, not a precise discrimination threshold. A threshold requires a dedicated repeatable adaptive or psychometric protocol and uncertainty estimate; defer until validated.

Vocal matching: error = 1200 * log2(F0 / target). Positive means high, negative means low. Mean absolute error uses absolute values of valid voiced frames, preferably time-weighted for variable frame intervals. Never count silence as correct; report valid-voiced coverage, and explicitly mark insufficient coverage. Octave errors remain visible. Report stability (e.g. standard deviation of cents in a specified valid hold window) separately from closeness to target.

Define initial error over the first qualified stable voiced window; time to target from first valid voiced onset until the first qualifying hold starts (report hold confirmation separately). Set gap/coverage rules and minimum confidence in the protocol; incomplete holds and no valid voice are unsuccessful or unmeasurable as appropriate, not zero-error successes.

## Data model (conceptual, not a shipped schema)

Session:
- schemaVersion, protocolId, protocolVersion, sessionId, module, mode
- startedAt/endedAt (ISO 8601), status, appVersion, optional user-selected device category
- tuningHz, stimulus bounds, waveform, durationMs, gapMs, level policy, difficulty, replay and feedback policies
- for vocal tasks: detector name/version, sampleRate, frame duration/hop, confidence and coverage rules, toleranceCents, holdMs, requested/effective capture settings where available
- trial records and derived summary; summary reproducible from trials

Trial:
- trialId, order, target/reference frequencies or note IDs, signed interval, response, correctness, responseTimeMs, replayCount, validity and reason
- optional vocal metrics: initial/final cents, MAE, stability, voiced coverage, hold time, time to target; nullable if not measurable
- optional derived, bounded pitch trace only with explicit recording preference; raw audio is not stored by default

Timing must use a monotonic clock for durations. Avoid microphone device IDs, names and other identifying metadata by default. Version exports and schema migrations. JSON export contains protocol and trial metadata; future CSV/Markdown reports must preserve comparability and distinguish missing fields. Delete/export are user-initiated.

## Initial progression heuristics

For practice, suggest difficulty changes after repeated sessions (e.g. 18/20 correct on two separate sessions under the same conditions). This is a configurable product rule, not a validated pass criterion. Do not equate it to a measured discrimination threshold. Never auto-upgrade during fixed assessments.
