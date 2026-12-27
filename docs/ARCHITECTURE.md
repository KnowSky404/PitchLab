# Architecture

PitchLab is a monorepo with two independent local-first clients. Web stays at the root, including its Workers configuration. [Apple](apple/DEVELOPMENT.md) uses SwiftUI, a local Swift package for music math and Pitch Direction rounds, and AVFoundation for playback and [foreground monitoring and vocal exercises](apple/PITCH_MONITOR.md). The round owns prompts and scoring. The view supplies monotonic time and passes a per-play token back with the player result. Only a matching successful completion enables answers. Each platform owns its runtime, accessibility, audio lifecycle and release workflow. [Shared vectors](../shared/test-vectors/README.md) exercise the same definitions without a shared executable.

The Apple HistoryStore writes a protected file per completed UUID before any optional network work. Foundation file moves separate device-only, pending and confirmed records. An injected adapter reconciles immutable summaries with the private CloudKit database in eligible developer builds. The [manual providers](apple/MANUAL_SYNC.md) use a separate, strict summary format and a protected local snapshot of imported scores. Preview, remote validation and atomic import stay outside the training path. See [iCloud and account boundaries](apple/ICLOUD.md).

[Pitch Direction exchange](DIRECTION_EXCHANGE.md) preserves immutable Web full sessions and Apple summaries as distinct variants. Web stores imports at an independent IndexedDB key, Apple in a separate protected snapshot. Neither client feeds exchanges into existing analytics.

The sections below describe the Web client.

## Stack

- TypeScript strict mode, React + Vite, Bun package manager and test runner.
- Web Audio API for synthesized reference tones and timing.
- IndexedDB for local structured records; no mandatory backend, remote audio analysis or user account.
- React Router, Tailwind CSS and local styles provide navigation, layouts and themes. The adapted shadcn/ui button uses Radix Slot and class-variance-authority. Icons use Lucide. Trend displays use native meters with visible counts.
- The idb wrapper preserves IndexedDB transactions. Zod validates settings and stored records. See [the measurement contract](MEASUREMENT.md).

## Source layout

    src/
      app/               shell, routing and global settings
      domain/music/      frequency, MIDI, note and cents math
      domain/training/   generators, protocols, scoring and session state
      domain/vocal/      versioned protocols, record validation, scoring
      audio/             AudioContext lifecycle, tone playback
      features/          training screens, live pitch plots, history and settings
      storage/           repositories, migrations and export
      components/        shared accessible UI
      i18n/              shared Chinese terminology and formatters
      styles/            palette, controls and responsive rules
    tests/               Bun unit and storage integration tests
    e2e/                 Playwright browser tests

Domain code must not depend on React, DOM or storage; inject random source and clock for tests. Avoid placeholder directories until real code is added.

## Audio math

Default tuning is A4=440 Hz, MIDI 69, 12-tone equal temperament (12-TET).

- Frequency from MIDI: f = 440 * 2^((m - 69)/12)
- Continuous MIDI from Hz: m = 69 + 12 * log2(f/440)
- Signed pitch error: cents = 1200 * log2(actualHz/targetHz)
- Target from cents offset: f2 = f1 * 2^(cents/1200)
- Reject non-finite/non-positive Hz. Keep precision internally; round only for display. Nearest-note mapping is different from measuring deviation against a specified target.

## Audio lifecycle

One lazily created AudioContext per active application; resume only after a user gesture. Use audio clock scheduling rather than UI timers for stimuli; apply short attack/release ramps to avoid clicks. Prevent overlapping playback and dispose source nodes. Provide explicit stop and recover from suspended/interrupted contexts.

The [Web engine](../src/audio/engine.ts) gives legacy `play` and explicit `playSchedule` one exclusive owner. Call from a foreground gesture. Another explicit request while a schedule is active returns `cancelled` without replacing it. A legacy audition replaces the current play. Switching from a legacy audition to an explicit schedule retires the audition. Navigation, hiding, page exit and a change of master volume stop playback.

[Preparation](../src/audio/toneSchedule.ts) copies and validates the full list before resume. The running audio clock and sample rate determine whether every frequency and envelope can be scheduled before any node is created. Allocate disconnected nodes after preflight. Cold oscillator creation can exceed 35 ms. Read the clock again to anchor automation once all nodes are ready. Configure every voice before starting the first. If the 35 ms lead expires during configuration, start nothing and require another gesture. All distinct ends must arrive for success. A 4 s unlock timeout and a separate playback deadline of 4 s plus lead and final offset can only signal failure. Each terminal path invalidates the owner, clears timers and handlers and releases nodes. Only the context survives for the next gesture.

The training state machine accepts play, playback completion, answer, next and stop events. UI handlers guard concurrent gestures synchronously. Settlement of a cancelled playback cannot unlock answers. Interrupted contexts invalidate the trial. A subsequent gesture can resume the shared context. A timeout handles stalled playback.

### Beat completion

The beat exercise passes a common `finishMs` to the explicit schedule owner. This is an offset from the schedule origin. Keep the last gain envelope ending at its original zero and delay only the last oscillator stop until five beats. Using the earlier gain release as the stop would cause a predictable 333⅓ ms difference in answer availability. The shared deadline removes this scheduled difference. The silence after the last audible pulse still varies. Callbacks and screen updates can also vary across runs.

Reject nonfinite deadlines, offsets shorter than the last envelope, offsets over 20 seconds and silent tails that collapse on the audio clock. Check the schedule before allocation and again at the final anchor. Include the silent tail in the watchdog and all interruption paths. Only normal completion of all sources permits a response. No UI timer enables a control. Omitted deadlines preserve the original stop times, including legacy playback. Beat, rhythm patterns, pitch-distance and interval practice share [unscored block transitions](../src/domain/training/twoChoicePractice.ts). Freeze the choice set per block. Generate four prompts per choice, shuffle the entire array and derive completion from its length. The original two-choice exercises keep their draw order. Interval practice also supports three choices. Each supplies its own event generator and derives feedback from the scheduled events.

The two rhythm routes share [controls](../src/features/RhythmPractice.tsx) and the [pulse definition](../src/domain/training/pulse.ts). Pattern comparison submits a single eight-pulse schedule with a nine-beat deadline. The gap between groups needs no UI timer or second audio owner. Each route starts a fresh block after a gesture. The generator receives an index within each answer category before the shuffle, allowing exact balance across pattern pairs without extra random draws.

## Opt-in microphone graph

VocalRun serializes permission, readiness, reference, guard, response and termination. The click unlocks the shared context and requests mono audio with echo cancellation, automatic gain and noise suppression disabled where possible. The whitelist records actual sample rate, channels and exposed processing flags or null. It never stores track labels, device IDs or samples. A late grant after cancellation stops its own tracks. Permission/readiness has a 30 s timeout. Media interruption, mute, disconnect, processor error, context suspension or a 2 s measurement stall invalidate the run. Hiding, page exit, volume changes and Stop abandon it. Cleanup stops tracks, disconnects the source, closes the worklet port and cancels playback. Only the shared context remains available for the next gesture.

Vite bundles processor.ts as a separate module. MediaStreamAudioSourceNode feeds an AudioWorkletNode with an untouched, silent output to clock the graph even for zero-channel silence. No input samples are copied to the output. The processor waits for a generation token, resets the window on each response and posts only estimates. Stale messages are ignored. At 25 estimates/s only every third estimate drives visual updates. The live buffer holds at most 150 entries. Each timed response stores at most 126 points if selected. Raw audio exists transiently inside the processing graph.

YIN uses a cumulative normalized difference over equal sample counts, box decimation to roughly 12–24 kHz, parabolic interpolation of raw differences and a second-period check for dominant harmonics. The latter compares normalized residuals at fractional periods using cubic interpolation on the original buffer. Doubling requires half-period residual above 0.002 and full-period residual below one quarter of it. MPM's normalized correlation would also support periodic signals but needs a peak selection policy. YIN met our error and processing targets with a single trough threshold and reusable arrays. No head-to-head MPM performance claim is made. The first valid trough can fall outside the 60–1050 Hz analysis window and is then rejected. Selectable targets use the inner 65–1000 Hz band. Silence, clipping, weak signals and poor periodicity produce null. Box averaging has limited alias rejection. Missing fundamentals, noisy rooms, music, breathy attacks, rapid transitions and extreme vibrato may cause omissions or wrong octaves. Confidence describes periodicity, not source identity or a calibrated probability. See [benchmarks](VALIDATION.md).

## Testing

- Music math: A4=440, C4≈261.625565, octave doubling and signed cents including octave offsets, invalid input.
- Generator: bounds, balance, repeatability with injected seed, consistent trial replay.
- State: no duplicate submissions, cancelled playback not scored, mode/protocol changes create new sessions.
- YIN: synthetic sine/harmonic mixtures, noise, silence, octave errors and varying sample rates; report accuracy, voiced coverage and latency separately. No invented confidence or real-voice performance.
- Storage: migration, reload, export and deletion, including failed/quota-limited writes.
- Manual audio checks on Safari (iPhone/iPad/macOS), Firefox and Chromium (Windows/macOS). See the [device checklist](VALIDATION.md).

## Delivery

Verify Web changes locally in Codex Cloud before merge under [the review policy](WORKFLOW.md). GitHub Actions runs the frozen Web checks on pushes to main only. Vite emits static assets served by Cloudflare Workers with SPA fallback. [Deployment](DEPLOYMENT.md) remains manual. No production resources are created by CI.

## Web route cleanup

Pitch and amplitude practice and its separate records share [one on-demand module](../src/features/ComparisonRoutes.ts). The first visit to either page needs that module. After it loads, the same document can switch between the two pages without another request. Ordinary History imports only the [link](../src/features/LocalLink.tsx) to this area. Loading the module does not authorize access to local records.

The Web router opts out of deferred transitions. A link activation and immediate Back can otherwise coalesce into a single render of the original route. Its cleanup would never run, allowing an old audio gesture or one-time confirmation to survive. Keep route changes immediate so existing layout-effect cleanup retires each owner. Lazy exercises have a localized loading state while the new module loads.
