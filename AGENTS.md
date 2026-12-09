# PitchLab — repository instructions

## Scope and source of truth

- Read README.md and docs/PRODUCT.md, docs/ARCHITECTURE.md, docs/MEASUREMENT.md, docs/ROADMAP.md before changing training behavior.
- Implement in small, testable vertical slices. Follow the current milestone; do not silently implement later features or claim planned features are complete.
- PitchLab is a public, general-purpose educational tool. Never commit personal learner profiles, real recordings, training exports, credentials or identifying metadata.
- Default UI language is Simplified Chinese for the initial release; retain English technical terms where helpful and keep UI strings separate from domain logic for future localization.

## Engineering

- Proposed stack: Bun, TypeScript (strict), React, Vite, Web Audio API, IndexedDB. Tailwind CSS and shadcn/ui are candidates; introduce only necessary dependencies. No backend, telemetry, account, AI API or cloud storage by default.
- Separate audio lifecycle, music math, exercise generation, scoring, persistence and UI. Keep domain logic pure and deterministic with injectable randomness/clock.
- Use a single managed AudioContext, explicit user gesture to enable sound, scheduled audio-clock playback, gain envelopes, non-overlapping trials and cleanup on navigation.
- Only request microphone permission when the learner explicitly starts a vocal exercise; release media tracks on stop/unmount. No raw audio persistence or network transmission by default.
- Distinguish pitch (Hz or cents), gain/amplitude and perceived loudness. Use equal-tempered A4=440 Hz as the default, with explicit tuning metadata.
- Guard invalid frequencies, silence, clipping, low-confidence frames and octave errors. Never present simulated data as actual measurements.
- Provide keyboard-accessible, responsive controls, visible focus, text feedback beyond color, and conservative default playback level.
- Never require forced high notes, excessive volume or painful phonation; present a stop/rest notice for discomfort.

## Validation and changes

- Add unit tests for music conversions, trial constraints, scoring and schema migration. Use seeded randomness for reproducibility in tests, not predictable answers in assessments.
- Once runnable code exists, provide Bun scripts for dev, build, typecheck and test; CI must use the committed lockfile and run checks on PRs. Do not claim checks passed unless actually run.
- Browser/microphone/audio behavior needs manual checks on desktop and mobile Safari/Chromium/Firefox as supported; document untested combinations.
- Keep assessment and practice metrics separate; preserve protocol versions and conditions. Do not make medical or clinical claims or promise a particular learning outcome.
- Update affected docs and acceptance criteria in the same PR. Use Conventional Commits. Do not force-push or merge without maintainer direction.
