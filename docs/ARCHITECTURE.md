# Architecture

v0.1.0 is a client-only single-page application.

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
      audio/             AudioContext lifecycle, tone playback
      features/          dashboard, direction, explorer, history and settings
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

The training state machine accepts play, playback completion, answer, next and stop events. UI handlers guard concurrent gestures synchronously. Settlement of a cancelled playback cannot unlock answers. Interrupted contexts invalidate the trial. A subsequent gesture can resume the shared context. A timeout handles stalled playback.

## Future capture constraints (v0.3)

Evaluate YIN or McLeod pitch detection against synthetic fixtures and consented samples. MediaDevices requires a secure context or localhost. Microphone capture must be opt-in. Keep audio frames in memory, stop tracks and workers when finished, no audio upload by default. Request raw-ish input when supported, but record actual sample rate and effective constraints; device DSP can differ. Avoid playback leakage during scoring. Evaluate window sizes, latency, confidence and low-F0 support before selecting the detector; consider AudioWorklet or worker only when measurements justify it.

## Testing

- Music math: A4=440, C4≈261.625565, octave doubling and signed cents including octave offsets, invalid input.
- Generator: bounds, balance, repeatability with injected seed, consistent trial replay.
- State: no duplicate submissions, cancelled playback not scored, mode/protocol changes create new sessions.
- Future detector: synthetic sine/harmonic mixtures, noise, silence, octave errors and varying sample rates; report accuracy, voiced coverage and latency separately. No invented confidence or real-voice performance.
- Storage: migration, reload, export and deletion, including failed/quota-limited writes.
- Manual audio checks on Safari (iPhone/iPad/macOS), Firefox and Chromium (Windows/macOS). See the [device checklist](VALIDATION.md).

## Delivery

GitHub Actions checks pull requests and main pushes using frozen dependencies. Vite emits static assets served by Cloudflare Workers with SPA fallback. [Deployment](DEPLOYMENT.md) remains manual. No production resources are created by CI.
