# Architecture

Status: proposed; no runtime code exists yet.

## Stack

- TypeScript strict mode, React + Vite, Bun package manager and test runner.
- Web Audio API for synthesized reference tones and timing.
- MediaDevices/getUserMedia for explicitly enabled microphone input (secure context or localhost).
- Pitch detector abstraction, initially evaluate YIN or McLeod Pitch Method against synthetic fixtures and manually reviewed human-voice samples with consent.
- IndexedDB for local structured records; no mandatory backend, remote audio analysis or user account.
- Responsive UI; optional PWA and Cloudflare Pages static deployment after validation. Tailwind/shadcn and chart libraries may be added when useful, not mandatory now.

## Proposed source layout (create with implementation)

    src/
      app/               shell, routing and global settings
      domain/music/      frequency, MIDI, note and cents math
      domain/training/   generators, protocols, scoring and session state
      audio/             AudioContext lifecycle, tone playback, mic capture
      audio/pitch/       detector interface, confidence and filtering
      features/          direction, explorer, identification, vocal, history
      storage/           repositories, migrations and export
      components/        shared accessible UI
      i18n/              UI text and terminology
    tests/               unit, fixtures and integration tests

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

Microphone capture must be opt-in. Keep audio frames in memory, stop tracks and workers when finished, no audio upload by default. Request raw-ish input when supported, but record actual sample rate and effective constraints; device DSP can differ. Avoid playback leakage during scoring. Evaluate window sizes, latency, confidence and low-F0 support before selecting the detector; consider AudioWorklet or worker only when measurements justify it.

## Testing

- Music math: A4=440, C4≈261.625565, octave doubling and signed cents including octave offsets, invalid input.
- Generator: bounds, balance, repeatability with injected seed, consistent trial replay.
- State: no duplicate submissions, cancelled playback not scored, mode/protocol changes create new sessions.
- Detector: synthetic sine/harmonic mixtures, noise, silence, octave errors and varying sample rates; report accuracy, voiced coverage and latency separately. No invented confidence or real-voice performance.
- Storage: migration, reload, export and deletion, including failed/quota-limited writes.
- Manual audio checks on Safari (iPhone/iPad/macOS), Firefox and Chromium (Windows/macOS). Browser feature support and microphone behavior remain unverified.

## Delivery

First runnable PR should include a committed Bun lockfile and scripts for dev/build/typecheck/test; add PR CI using frozen install, typecheck, unit tests and production build. Do not add a CI workflow before the scripts exist. No production deployment or external resource creation in bootstrap.
