# Roadmap

v0.1 is implemented and awaits manual acceptance. Later milestones are planned. Versions and scope may be adjusted based on testing.

| Version | Scope                                                                                                   | Exit criteria                                                                                 |
| ------- | ------------------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------- |
| v0.1    | App shell, music math, audio engine, Tone Explorer, Pitch Direction, local session history, JSON export | Build/tests pass; 20-trial flow works; audio checks documented                                |
| v0.2    | Reference-assisted note identification, optional unreferenced mode                                      | Configurable note sets; protocol-specific scoring and history                                 |
| v0.3    | Microphone pitch monitor, glides, guided single-note matching, no-visual assessment                     | Detector fixtures, privacy/lifecycle checks, device manual tests and meaningful error metrics |
| v0.4    | Extended analytics and protocol comparisons, CSV/Markdown export                                        | Comparable history, versioned exports and deletion/migration tested                           |
| v0.5    | Interval and beat training                                                                              | Separate reproducible protocols and scoring                                                   |
| v0.6    | Scales and short melody imitation                                                                       | Transposable exercises in comfortable ranges                                                  |
| v0.7    | Adaptive difficulty and individualized practice                                                         | Documented adaptation rules, practice/assessment separation                                   |
| v1.0    | Integrated training platform                                                                            | Stable release with tested core workflows, accessibility and documentation                    |

## Next steps

Complete the [physical audio checks](VALIDATION.md) before release. For v0.2, start with a labelled reference, a small note set and explicit octave. Version that protocol independently and test chance levels, replay identity and answer concealment before adding optional unreferenced trials.

Do not publish a release or mark a milestone complete until acceptance criteria are satisfied. Manual sync is optional. No account, automatic cloud sync, microphone upload, paid API or personal profile is part of v0.1.
