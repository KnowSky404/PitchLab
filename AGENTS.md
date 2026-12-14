# PitchLab — repository instructions

## Scope and source of truth

- Read README.md and docs/PRODUCT.md, docs/ARCHITECTURE.md, docs/MEASUREMENT.md, docs/ROADMAP.md before changing training behavior.
- Implement in small, testable vertical slices. Follow the current milestone; do not silently implement later features or claim planned features are complete.
- PitchLab is a public, general-purpose educational tool. Never commit personal learner profiles, real recordings, training exports, credentials or identifying metadata.
- Default UI language is Simplified Chinese for the initial release; retain English technical terms where helpful and keep UI strings separate from domain logic for future localization.

## Engineering

- Stack: Bun, TypeScript (strict), React, Vite, Web Audio API, IndexedDB. Use Tailwind and the local button component where appropriate. No backend, telemetry, account, AI API or cloud storage by default.
- Separate audio lifecycle, music math, exercise generation, scoring, persistence and UI. Keep domain logic pure and deterministic with injectable randomness/clock.
- Use a single managed AudioContext, explicit user gesture to enable sound, scheduled audio-clock playback, gain envelopes, non-overlapping trials and cleanup on navigation.
- No microphone in v0.1. Future capture must be opt-in with track cleanup and no audio upload.
- Distinguish pitch (Hz or cents), gain/amplitude and perceived loudness. Use equal-tempered A4=440 Hz as the default, with explicit tuning metadata.
- Guard invalid frequencies, silence, clipping, low-confidence frames and octave errors. Never present simulated data as actual measurements.
- Provide keyboard-accessible, responsive controls, visible focus, text feedback beyond color, and conservative default playback level.
- Never require forced high notes, excessive volume or painful phonation; present a stop/rest notice for discomfort.

## Validation and changes

- Add unit tests for music conversions, trial constraints, scoring and schema migration. Use seeded randomness for reproducibility in tests, not predictable answers in assessments.
- Once runnable code exists, provide Bun scripts for dev, build, typecheck and test; CI must use the committed lockfile and run checks on PRs. Do not claim checks passed unless actually run.
- Keep docs/VALIDATION.md current. Report untested combinations. Use Workers Static Assets and never deploy during bootstrap.
- Keep assessment and practice metrics separate; preserve protocol versions and conditions. Do not make medical or clinical claims or promise a particular learning outcome.
- Update affected docs and acceptance criteria in the same PR. Use Conventional Commits. Do not force-push or merge without maintainer direction.

## Delivery and review

- Start from verified main on a task branch. Record scope, base, risk, acceptance, authorization and progress in ignored .task/ or PR. Reconcile after restart.
- R0 docs need diff and CI. R1 UI adds scoped tests and remote review. R2 features add affected full suites, critical E2E, isolated acceptance and rollback. R3 includes CI controls, credentials, privacy and migrations. Also require independent local AI review by a separate agent, security review, negative paths, recovery and explicit release authorization.
- Block P0/P1, material acceptance or safety failures and missing evidence. Batch feedback. Stop unresolved work for Owner decision after 0/2/3/3 full cycles respectively. Verify final head/base, reviews and integrated tree before authorized release. Merge and deploy require separate authorization. See docs/WORKFLOW.md.
