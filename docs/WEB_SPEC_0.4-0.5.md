# Web training specification through v0.5

A covers History evidence. B adds the shared playback primitive. C adds [local storage infrastructure](EXERCISE_RECORDS.md) for the two fixed D comparisons. D runs in memory at `/compare` with optional confirmed saving and separate management at `/comparisons`. E includes [adaptive practice](ADAPTIVE_PRACTICE.md) at `/adaptive`. F adds guided note identification at `/notes`. G1 adds pitch distance practice at `/distance`. G2 adds interval practice at `/intervals`. H1 adds beat practice at `/beat`. H2 adds rhythm pattern comparison at `/patterns`. Adaptive estimation and relative-pitch assessment remain proposals. I covers integrated acceptance. Do not infer release, physical verification or a new Apple parity target from this plan.

## Web 0.5.0-dev.1 candidate · Unreleased

The Web package moves from `0.3.0-dev.1` to `0.5.0-dev.1` to reflect the integrated v0.4 and v0.5 work. New Direction and vocal sessions, saved comparisons and History JSON exports carry the writer’s version. Existing records retain their original version. The [comparison format](EXERCISE_RECORDS.md) accepts a numeric version with an optional `-dev.N` suffix. A beta or rc suffix would prevent saving comparisons. No schema migration, protocol change or Apple version change is needed.

The five new listening exercises keep results in memory. Guided notes offers practice and a C4-assisted assessment with feedback only after completion. Remembering the previews or counting notes can help. The other four are practice only. In pitch distance, one pair can reveal the answer. In rising intervals, an extreme final note can help. In beat practice, the last gap or the wait before answering can give a clue. In rhythm patterns, one closely spaced pair can identify a difference. These exercises cannot establish general ability or device timing.

**Physical acceptance pending.** Follow the [manual release checklist](VALIDATION.md#manual-release-checklist) on iPhone, iPad and macOS Safari, plus Chromium and Firefox on macOS and Windows. Repeat with speakers and headphones using a disposable profile.

1. Check all five routes in both languages. Try direct loads, reload, Back, touch, keyboard, zoom and light and dark appearance.
2. Start quietly. Check gesture-only playback, gaps, clean stops, replay limits and feedback timing. Interrupt with a volume change, backgrounding, screen lock, calls or output disconnection. Check silent mode where available. Require a fresh gesture to restart.
3. Verify synthetic History and comparison backups separately across upgrade and rollback. Record OS, browser, output and reproduction steps without identifiers. Complete the remaining [physical vocal checks](VALIDATION.md#physical-vocal-acceptance--pending-on-every-platform-above) before release.

Synthetic browser checks cannot establish physical audibility, latency or Safari behavior. Publication and deployment require separate authorization.

## Baseline and constraints

Read [Product](PRODUCT.md), [Roadmap](ROADMAP.md), [Measurement](MEASUREMENT.md), [Architecture](ARCHITECTURE.md), [Design](../Design.md), [Validation](VALIDATION.md) and [Workflow](WORKFLOW.md) together. Initial Web source review at `dd9ffdaaf27f0547a81875009d4a9524c99f122716bbebae07782e4e1385f485`, package 0.3.0-dev.1. Keep the separate baseline in [Apple parity](apple/WEB_PARITY.md) frozen. No changes to native clients, shared fixtures, assets, provider formats or exchange contracts.

- [Training](../src/domain/training/session.ts) already scores valid answers and keeps missing counts. [Trends](../src/domain/training/analytics.ts) require two completed rows and show recent results. The practice recommendation is a goal rule. A single 20-pair assessment cannot establish a discrimination threshold.
- [History](../src/features/History.tsx) applies local filters, hides unfinished assessment feedback and separates exchange. [Reports](../src/storage/analysis.ts) already group completed rows and compare matched vocal conditions. Preserve them. A adds a read-only view of all selected fixed-level assessment evidence, including single sessions, without changing those exports.
- [Storage](../src/storage/index.ts), [schema](../src/storage/schema.ts) and [sync](../src/storage/sync.ts) accept Direction v1 and vocal v2. Unknown rows can be skipped on read and block snapshots. A new exercise must never masquerade as either. [Audio](../src/audio/engine.ts) keeps fixed-gain references and accepts [explicit event schedules](../src/audio/toneSchedule.ts) through the same playback owner. D shares this owner with the existing routes.

## Requirement, design and dependency matrix

Each row identifies one exclusive writer scope per draft. Integration owns route, History, shared styles and documentation edits serially. Reconcile current main and obtain fresh review on each candidate. Split exercises into individual drafts. Never merge a draft to unblock another.

| Slice and requirement            | Depends on and design owner                              | Measurable exit beyond common gates                                                                                                                 |
| -------------------------------- | -------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------- |
| A · v0.4 evidence                | Existing Direction v1, History reader                    | Exact strata, 10/20 Wilson check, no hidden-score leakage, unchanged backup and practice behavior                                                   |
| B · controlled stimuli           | Audio writer, independent of A                           | Preflight whole event list. Zero nodes scheduled for invalid input. Exact v1 frequencies, timing and gain, one completion after replay/cancel races |
| C · local records                | Storage writer, independent of B, R3 before any new save | Separate database and export round trip. Legacy fixtures survive import, clear, conflict, quota and rollback unchanged                              |
| D · pitch and level              | B for playback, C for optional local records             | Factor counts below, deterministic replay, no answer correlation with level direction, separate digital-level control                               |
| E · adaptive estimates           | B + C + D validation, threshold writer                   | Frozen procedure, simulation report, repeat and independent fixed confirmation. Suppress unsupported estimates                                      |
| F · v0.5 guided identification   | B for playback, C only for a future reviewed save        | Known notes preview, fixed reference, balanced answer sets, hidden target, exact replay and distinct chance strata                                  |
| G · relative pitch and intervals | B + C, one writer per exercise                           | Transposition checks, exact signed ratios and category balance, no shared scores                                                                    |
| H · beat and rhythm              | B + C, one writer per exercise                           | Onsets and durations match fixtures, balanced alternatives, no tap-latency inference                                                                |
| I · integrated acceptance        | A–H, Web integration writer                              | Fresh clean preview, import/export and failure recovery in three engines, all guidance in both languages, device gaps recorded                      |

## A · History evidence

Use the existing filtered Web rows only. Group validated pitch-direction v1 assessments by the full protocol, master volume and applied gain. A completed-only numerator and denominator sum correct and valid answered trials across **all** matching completed sessions. Include group size, n and uniform two-choice chance (50%). Count unfinished sessions, their answered trials, omissions (including unstarted) and invalid attempts separately. Invalid and missing can overlap. Never read unfinished correctness into the calculation. Hide groups without completed assessments. No practice scores, imported exchange rows, vocal data, threshold, progress inference or export changes.

Show a descriptive 95% Wilson score interval using z = 1.96. For p = correct/n and d = 1 + z²/n, center = (p + z²/(2n))/d and radius = z × √((p(1−p) + z²/(4n))/n)/d. Clamp to [0,1], display one decimal percentage point, return no interval for an empty denominator. At 10/20 show 29.9%–70.1%. This working model assumes independent answers with constant success probability. Balanced prompts, learner repetition, practice effects, changing devices and omitted sessions can invalidate that assumption. It cannot measure hearing, improvement or individual ability. Do not apply this model to adaptive responses.

## B and C · Gates before new exercise records

1. Preserve the existing shared AudioContext and v1 path. For new schedules, validate the entire bounded list before creating nodes (1–32 events, finite nonnegative ordered onsets, no overlap, positive durations covering ramps, last end ≤ 20 seconds, 110–880 Hz below Nyquist, sine, 0 < peak ≤ 0.16 before master volume 1–100%). Schedule against the audio clock after a gesture. Guard stale unlock, cancel, completion and repeated gestures by run/play tokens. Stop and disconnect on interruption, navigation, hiding, volume change, failure or timeout. Retry requires another action. Compare scheduled values in silent tests.
2. Dedicated IndexedDB `pitchlab-exercises` v1 with immutable completed attempts keyed by random UUID. Explicit local Save after feedback. Keep unsaved results visible on quota/abort and retry the same ID. No unfinished scores. Abandon discards unsaved work with a visible explanation. No audio, devices, credentials, identifying notes or provider access. Keep the existing `pitchlab` v3 database untouched.
3. Separate, strictly validated JSON envelope `{format:"pitchlab-exercises", version:1, exportedAt, attempts}`. Require protocol ID/version, app version, mode, timestamps, tuning, volume, full conditions, chance model, planned count, per-trial stimuli, response, validity/reason, replay count and monotonic response duration. Recompute truth and summaries. Reject unknown variants, malformed orders, impossible stimuli, mismatched counts and conflicting IDs before an atomic write. Limit file size and counts before allocation. Preview additions and duplicates, reconfirm inside transaction, abort on stale conflict. Identical repeat import adds zero. Protect formula-leading CSV cells and escape report text in any separate derived reports.
4. Label both datasets and their scopes at History, export, import, clear and sync entry points. New records are device-only, excluded from legacy backup, manual sync and exchange. Provide separate selected/all download, restore, delete and confirmed clear before enabling Save. Test old v1, mixed v2, settings, traces and exchange bytes before and after failures. Older clients retain their own records. Rollback leaves the separate database intact for a compatible reader.

## D · Fixed comparisons in memory

The [generator and results](../src/domain/training/comparison.ts) implement two separate protocols. From Overview or Tone Explorer open [Pitch and amplitude](../src/features/Comparison.tsx). Examples are labelled before playback and generate no answer or result. The A4 example doubles the digital peak. Rising 700 and 1200 cent examples start at 220 Hz with both peaks at 0.12. These two differences are excluded from D scoring. Legacy Direction v1 retains all eight levels, its common first-tone support and fixed gain.

### Pitch direction with varying gain v1

Choose a fixed d of 10, 25, 50, 100, 200 or 400 cents for the entire block. For each pair independently draw an unsigned 32-bit Web Crypto word and divide by 2³² to obtain u in [0, 1). Set r = 2^(d/1200). Draw the lower frequency as 110 × (8/r)^u Hz and multiply by r for the upper, clamping endpoint roundoff at 880 Hz. This samples a log-uniform grid over the same unordered frequency support for either pitch direction and every gain cell. Present lower then upper or the reverse. Derive truth from scheduled frequencies. The two choices are higher second and lower second.

Let L = 0.08 and H = 0.16 denote digital peaks before master scaling, in chronological order. For **each** pitch sign use these counts.

| Mode       | LL  | HH  | LH  | HL  | Total per sign |
| ---------- | --- | --- | --- | --- | -------------- |
| Practice   | 1   | 1   | 2   | 2   | 6              |
| Assessment | 2   | 2   | 4   | 4   | 12             |

Thus equal, rising and falling gain occur equally often per sign, with identical absolute peak marginals at each position. Gain values within a pair are constrained. All eight fixed rules mapping just those three gain orders to pitch choices score 50% over a complete block.

For one random trial with equal sign priors in an ideal continuous log-frequency model, a single fixed position has two uniform distributions on [0, W] and [d, 3600] cents above 110 Hz, W = 3600 − d. Overlap width W − d gives optimal accuracy 1/2 + d/(2W), at most 56.25% at 400 cents. This calculation is theoretical. It gives no empirical bound on people, finite-precision cues, sequence history or combined strategies.

### Digital gain order v1

Both tones are A4 at 440 Hz. Use LH and HL six times each in practice or twelve times each in assessment. Ask which generated peak is larger, first or second. Positive master scaling preserves order. Absolute level alone may reveal the answer. Neither exercise establishes perceived loudness, audibility or calibrated sound pressure.

### Conduct and reporting

Shuffle each full block once with Fisher–Yates using Web Crypto words, rejecting the incomplete modulo tail before reduction. Fail closed after 32 rejected draws per index. Only tests inject deterministic draws. Both tasks use 400 ms sine tones at offsets 0 and 600 ms, linear 12 ms attack and 25 ms release, fixed integer master 1–100% applied once. Every play requires a gesture. Accept one answer only after both tones end. Measure monotonic response time from the last successful completion.

Practice gives immediate text feedback and up to 32 exact replays before answering. Assessment gives one play and withholds all feedback until completion. No per-pair hints in the visible or accessible UI. Stop, hiding, navigation, volume changes, observed context interruptions, scheduling failures or audio watchdog expiry discard incomplete work. Show unanswered counts on interruption while on the page. Leaving discards everything. Never automatically retry.

Report completed blocks separately by task, mode, volume and difference. Show correct count, n, accuracy and descriptive 95% Wilson limits overall and by true choice. For pitch also split by gain order and sign, equal versus unequal, and aligned versus opposing directions. Independence and constant accuracy are approximations. Uniform guesses give 50% for both tasks. Other strategies may do better. No causal, clinical, isolated relative-pitch, improvement or threshold claim.

A completed comparison can be saved explicitly after [validation and preview](EXERCISE_RECORDS.md). No automatic storage, legacy History entries, exchange or sync. Require one-use confirmation intents revoked on dismissal, exit, scope, file, selection or observed data changes. Ignore stale async completions. Comparing snapshots cannot detect a change followed by an identical restoration. Keep separate selected and full export, confirmed restore, individual delete and confirmed clear independent of legacy operations.

## E · Adaptive practice and proposed experiment

[Practice and simulation results](ADAPTIVE_PRACTICE.md) cover a separate in-memory 16-answer maximum exercise. Only the next practice step can be suggested. The following longer experiment remains offline. No estimate, assessment or storage is enabled for adaptive practice.

- Experimental pitch task at fixed digital gain. Two independent tracks start at 100 and 400 cents. Draw signs independently with probability 1/2 and use a common reference band suitable for 800 cents. After two consecutive correct answers divide the difference by √2 and reset the streak. After one miss multiply by √2 and reset. Bound at 6.25–800 cents. Count reversals only on actual movement changes, recording the level before moving. Stop at 10 reversals or 60 valid trials per track. End without an estimate on interruption, insufficient reversals or three cumulative blocked boundary requests on either track. Persist full decisions and stopping reason. Candidate per track = geometric mean of last six reversal levels. Show both tracks and spread. Never convert fixed v1 results into a threshold.
- Before exposing estimates, freeze test seeds and run ≥1,000 simulated pairs of tracks per case. Include chance, ceiling, nonstationary, and monotone observers at 25, 100 and 400 cents with P(correct | x) = 0.5 + 0.5/(1 + √2 × (target/x)²). Report two-track completion, separate confirmation yield, boundary rate, bias, median absolute log error and empirical 5th–95th percentiles per case. Require ≥80% completion and median absolute error ≤0.5 octave of the difference for each monotone case, and ≤5% displayed estimates for chance and ceiling. Keep estimates disabled on failed gates. These are proposed engineering tolerances, not evidence of human validity.
- Withhold a combined estimate if two tracks differ by more than a factor of two. At the geometric midpoint run a separate fixed 40-trial balanced confirmation with no adaptation or replay. Show confirmation n, accuracy and descriptive Wilson limits separately. Require limits above chance and spanning the design target 1/√2 before labelling the estimate supported. Show inconclusive otherwise. Simulation spread and track disagreement describe different sources of uncertainty. Never give a clinical interpretation.

## F–H · Web v0.5 listening tasks

Use original short synthetic exercises only. Each task has a separate protocol ID, version, stimulus conditions, option set and record. Practice gives immediate textual feedback and exact replay. Assessment uses single playback per question and delayed feedback after all answers. Shuffle balanced blocks with unpredictable production draws, inject deterministic draws and clocks in tests. Keep targets, order and timing identical on replay. Guard duplicate responses. No answer, frequency, correctness or identifying visual/accessible label before submission or during an assessment. Use 4 trials per alternative in practice and 8 in assessment for F–H except for the offline relative-pitch assessment fixture below. D uses its own counts and E uses its own stopping rule. Show chance 1/k only for uniform guessing among k alternatives.

### F · Guided note identification

Open `/notes` from Overview. The in-memory protocol `guided-notes` v1 uses octave 4 in twelve-tone equal temperament at A4 = 440 Hz. Choose E4/G4 (MIDI 64/67) or D4/F4/A4 (62/65/69). Before starting, preview C4 or any selected option as a single unscored note. Each question plays C4 (60), then one target. Use the same digital gain (0.12 scaled by master volume), sine waveform, 400 ms duration, 12 ms attack and 25 ms release. Allow 200 ms of silence between notes. Compute frequency from MIDI without rounding. Derive the correct choice from the scheduled second note. No other sound or target-dependent interface cues accompany the pair. Start quietly, stop for discomfort and make no calibrated loudness claim.

| Mode       | Presentations per target | Two choices | Three choices | Replay and feedback                                                                       |
| ---------- | ------------------------ | ----------- | ------------- | ----------------------------------------------------------------------------------------- |
| Practice   | 4                        | 8           | 12            | Up to two identical replays before answering. Immediate feedback including the final pair |
| Assessment | 8                        | 16          | 24            | One listen. Neutral acknowledgment until the whole block is complete                      |

Shuffle all presentations together using Fisher–Yates with fresh browser random 32-bit words. Reject the incomplete tail before taking a remainder. End without starting the block if a draw fails or all 32 tries for an index are rejected. Each position has equal marginal target probabilities. Fixed counts make successive targets dependent. Uniform independent guesses have expected accuracy 50% or 33⅓% for their respective sets. Remembering previews, counting previous presentations or recognizing the target alone can help. The task cannot isolate relative pitch, establish absolute pitch or measure general proficiency.

Keep the reference, set, protocol version, mode and volume visible. Preview is unavailable during a block. Every playback requires a gesture. Enable answering once only after the shared owner reports successful completion. On stop, page exit, background, master volume change, playback timeout or observed context interruption, discard unfinished work. On the exercise page report how many questions remained unanswered without scoring omissions. Never resume or advance from stale callbacks.

Only a complete block displays correct/total, counts and errors by true target, mistaken choices and a question review. Separate every block and never pool choices, modes or conditions. State expires on exit. No storage, legacy History, sync or export. Any future save requires an independently reviewed strict validator, explicit separate permission and recovery controls. An unreferenced exercise would require a new protocol and baseline.

### G1 · Pitch distance practice

The in-memory `relative-distance` v1 exercise asks which of two pairs spans the larger pitch distance, regardless of direction. Choose both starting notes independently with replacement from MIDI 60, 63, 67 and 70. For 300 cents swap 60↔63 or 67↔70. For 700 cents swap 60↔67 or 63↔70. Shuffle four of each answer order together with unpredictable, rejection-sampled 32-bit draws. Each original sine lasts 400 ms with attack 12 ms, release 25 ms, gain 0.12 scaled by master volume and A4 = 440 Hz. The onsets are 0, 600, 1,600 and 2,200 ms. Silence between pairs is three times the silence within pairs. Derive feedback from the scheduled notes and verify the unrounded frequency ratios.

Practice consists of eight questions. Allow two exact replays per question before a response. Show immediate textual feedback with both gaps, followed by an explicit next gesture. Clear the run on stop, volume change, exit, backgrounding or observed audio failure. No aggregate, persistence, export or assessment. A uniform guess averages 50%. Recognizing the first pair alone can reveal the answer.

**Assessment on hold.** The proposed fixture uses all 16 ordered starting combinations, including repeats, once for each answer order. Each mapping is a permutation. Both start and end combinations are perfectly balanced. These properties apply to that fixture only. Offline enumeration of the best fixed rules gives the following correct counts. The numbers describe synthetic strategies, not humans.

| Available information                                                  | Correct out of 32 |
| ---------------------------------------------------------------------- | ----------------- |
| Only the two starts, or only the two ends                              | 16                |
| Only the two movement directions                                       | 16                |
| Relative rank of the four pitches, including ties                      | 24                |
| Starts plus directions                                                 | 28                |
| Whether the first pair crosses the low (60/63) and high (67/70) groups | 32                |

The 300-cent pair always stays in one group and the 700-cent pair always crosses. Because one is always paired with the other, recognizing just one interval is sufficient even with transposition. Before any assessment, separately review a design that does not let either pair alone determine the answer. Check rank, direction, endpoint and single-pair strategies again. Do not infer general relative-pitch ability.

### G2 · Interval practice

Open `/intervals` from Overview. The in-memory `interval-identification` v1 practice asks how far a single pair rises. A semitone is 100 cents. Use the musical names as learning labels for these distances in twelve-tone equal temperament. No notation or knowledge of enharmonic spelling is required.

| Choice  | Musical name   | Semitones | Cents |
| ------- | -------------- | --------- | ----- |
| Smaller | Minor third    | 3         | 300   |
| Middle  | Perfect fourth | 5         | 500   |
| Larger  | Perfect fifth  | 7         | 700   |

Choose smaller and larger for eight questions or all three for twelve. Fix the selected set for the block. Generate four presentations per choice. For each presentation draw a fresh first MIDI note uniformly from 48 through 71 (C3 through B4), independently with replacement. Add the selected positive number of semitones. Use the rejection sampling and whole-block shuffle from F. Both tones are original 400 ms sines, 200 ms apart from first release end to second onset. Use A4 = 440 Hz, 12 ms attack, 25 ms release and peak 0.12 scaled by master volume. Every pair ends 1,000 ms after its first onset.

Validate both scheduled frequencies against the unrounded MIDI conversions. Require a positive MIDI step count in the selected set and a signed 1,200 × log₂(second Hz / first Hz) within 10⁻⁹ cent of that interval. Reveal the answer, distance and diagram only after a response. Two exact replays per question are available before answering. Each play requires a gesture. Stop, volume change, navigation, background, timeout and audio interruption discard the unfinished block. No total score, assessment, storage or sync.

**Shortcut check.** At a fixed position before earlier answers are known, the 24 starts are equally likely for each interval. A uniform guess averages 50% or 33⅓% depending on the set. Across the 48 or 72 equally likely cells, any single first note is compatible with all choices. The second note spans MIDI 51–78. For each of those 28 endings, an ideal rule using just that pitch can identify one cell correctly. This gives 28/48 or 28/72, respectively. Extreme endings can identify the interval uniquely. Counting previous answers can help because each interval occurs four times. These are theoretical properties of the exercise. Do not infer general relative pitch or hearing ability.

### H1 · Beat practice

Open `/beat` from Overview. The in-memory `beat` v1 exercise asks whether the fifth pulse is early or late. At 90 BPM calculate each onset in milliseconds as beat index × 60,000 / 90. Play four steady pulses at beat indices 0, 1, 2 and 3. The expected fifth beat is at index 4. Use identical isolated 440 Hz sine pulses lasting 60 ms with 12 ms attack, 25 ms release and nominal digital gain 0.12 scaled by master volume. No other sounds, microphone, recording or tap input.

| Answer | Fifth onset in beats | Last onset gap | Silence after fifth pulse | Scheduled completion |
| ------ | -------------------: | -------------: | ------------------------: | -------------------: |
| Early  |                 3.75 |         500 ms |                   773⅓ ms |            3,333⅓ ms |
| Late   |                 4.25 |        833⅓ ms |                    440 ms |            3,333⅓ ms |

Derive feedback from the signed difference between the scheduled last onset and the expected fifth beat. Shuffle four of each answer together using Fisher–Yates with fresh browser random 32-bit words and the same rejection rule as guided notes. All 70 balanced orders are possible. Each position is equally likely to be early or late. Fixed counts make successive answers dependent. **Practice only.** Uniform guesses average 50%. Counting how often each answer has appeared, comparing just the last gap or noticing the wait after the fifth pulse can help. Never present a score, tap accuracy, rhythm skill, device timing or calibration. No storage or sync.

A gesture starts each question or replay. Allow two exact replays before answering. Use the [common deadline](ARCHITECTURE.md#beat-completion) for all plays. Keep status, labels, keyboard order and controls independent of the answer until the learner responds. No countdown or visual metronome. Require all five sources to finish before enabling choices. Show immediate text with the quarter-beat offset, the last gap and a diagram only after answering. Stop, navigation, backgrounding, master volume changes, audio interruption or timeout retire the whole run, including during silence. Discard stale callbacks and require a fresh gesture. Never turn the unanswered count into a result.

### H2 · Rhythm patterns

From Overview open `/patterns`. The in-memory `rhythm-patterns` v1 exercise asks whether two four-pulse groups have the same rhythm. Use H1's 90 BPM clock and identical 60 ms sine pulses at 440 Hz with 12 ms attack, 25 ms release and digital peak 0.12 scaled by master volume. Each pattern spans four beats. Leave one extra beat between groups so the gap from pulse four to pulse five is two beats. Schedule both groups from one origin.

| Pattern                 | First group onsets in beats | Second group onsets in beats |
| ----------------------- | --------------------------- | ---------------------------- |
| A · steady              | 0, 1, 2, 3                  | 5, 6, 7, 8                   |
| B · delayed third pulse | 0, 1, 2.5, 3                | 5, 6, 7.5, 8                 |

Use two each of AA, BB, AB and BA. Apply the H1 whole-block shuffle. Before hearing any questions, each of the 2,520 orders is equally likely. At any position, each group alone has the same distribution for both answers. Derive “same” or “different” from the scheduled onset grids. Hold the last oscillator at zero gain until beat 9 (6,000 ms) for every pairing. Enable answers only after all eight sources finish. Use H1's gesture, replay, cancellation and interruption rules, including during both pauses. Keep controls and labels neutral. After each answer describe both groups in text and show their aligned pulse diagrams.

**Practice only.** Uniform guesses average 50%. A single close pair anywhere in the question gives away “different”. The two third pulses are five beats apart for a match and 4½ or 5½ beats apart for a difference. Counting past answers can also help because totals are fixed. Never interpret performance as general rhythm skill or timing precision. No tapping, total score, assessment, recording, saving or sync.

## Common acceptance and recovery

Use existing neutral panels, semantic headings, text beyond color, visible focus, 44 CSS px control targets and wrapping labels. Verify keyboard flow, 320 px and desktop layouts, zoom, light/dark, Simplified Chinese and English. Exercise empty data, invalid filters, interrupted playback, failed save and retry through public controls. No new microphone access, telemetry, external media, account, automatic upload, songs or health claims.

For every candidate follow [local gates](WORKFLOW.md#before-merge) and [browser checks](VALIDATION.md). Use synthetic fixtures only. Record exact head, fresh main, merge preview and tree, command outcomes, independent local and remote reviews, security findings and rollback in the draft. Recheck after base movement. Restore the previous Web bundle for rollback and retain local data. Device audibility, capture and latency stay pending until physical checks. Release requires separate authorization.
