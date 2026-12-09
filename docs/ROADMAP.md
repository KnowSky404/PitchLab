# Roadmap

All milestones below are planned, not released. Versions and scope may be adjusted based on testing.

| Version | Scope | Exit criteria |
| --- | --- | --- |
| v0.1 | App shell, music math, audio engine, Tone Explorer, Pitch Direction, local session history, JSON export | Build/tests pass; 20-trial flow works; audio checks documented |
| v0.2 | Reference-assisted note identification, optional unreferenced mode | Configurable note sets; protocol-specific scoring and history |
| v0.3 | Microphone pitch monitor, glides, guided single-note matching, no-visual assessment | Detector fixtures, privacy/lifecycle checks, device manual tests and meaningful error metrics |
| v0.4 | Analytics, protocol comparisons, CSV/Markdown export | Comparable history, versioned exports and deletion/migration tested |
| v0.5 | Interval and beat training | Separate reproducible protocols and scoring |
| v0.6 | Scales and short melody imitation | Transposable exercises in comfortable ranges |
| v0.7 | Adaptive difficulty and individualized practice | Documented adaptation rules, practice/assessment separation |
| v1.0 | Integrated training platform | Stable release with tested core workflows, accessibility and documentation |

## Next implementation PR

1. Initialize React/Vite/TypeScript with Bun and commit lockfile.
2. Implement pure music math and audio lifecycle, with tests.
3. Build Tone Explorer and Pitch Direction practice/assessment.
4. Add local session history, versioned JSON export and reset controls.
5. Add CI for typecheck, tests and build; verify desktop/mobile audio behavior and document gaps.

Do not publish a release or mark a milestone complete until acceptance criteria are satisfied. No account, cloud sync, microphone upload, paid API or personal profile is part of v0.1.
