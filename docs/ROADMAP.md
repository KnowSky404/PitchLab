# Roadmap

## Apple milestones

Native 0.1.0 includes unscored Tone Explorer, local preferences, shared numerical validation and Pitch Direction v1 practice and assessment with local History. [Manual Gist and WebDAV sync](apple/MANUAL_SYNC.md) uses dedicated Apple files. [Pitch Direction exchange](DIRECTION_EXCHANGE.md) supports completed Web sessions and native summaries. Live provider validation remains open. Private iCloud sync for new rounds is opt-in in configured developer builds, pending physical acceptance. Next, verify listening, interruption recovery and output routes on real devices. Pitch Monitor, Control and Matching need physical acceptance. Vocal summaries stay separate from direction analytics and sync. Validate capture and latency independently. macOS remains a future option.

## Web milestones

v0.1 is implemented. The v0.2 and v0.3 vocal foundations are implemented. See the [Web v0.4–v0.5 plan](WEB_SPEC_0.4-0.5.md) for staged implementation and evidence gates. All three await [physical acceptance](VALIDATION.md).

| Version | Scope                                                                   | Exit evidence                                                             |
| ------- | ----------------------------------------------------------------------- | ------------------------------------------------------------------------- |
| v0.1    | Direction, Tone Explorer, history and JSON                              | Balanced tests and audible playback                                       |
| v0.2    | Live pitch, comfortable anchors and voluntary control                   | Synthetic benchmarks, microphone privacy, device checks and glide results |
| v0.3    | Matching, active correction and unassisted assessment                   | Isolated references, concealed feedback and reproducible metrics          |
| v0.4    | Advanced analytics, pitch versus loudness and adaptive thresholds       | Controlled comparisons and uncertainty                                    |
| v0.5    | Reference-assisted identification, relative pitch, intervals and rhythm | Independent protocols and chance baselines                                |
| v0.6    | Scales, melody imitation, comfortable range exploration and singing     | Transposable exercises                                                    |
| v0.7    | Adaptive training and individual plans                                  | Transparent adaptation rules                                              |
| v1.0    | Integrated validated music learning platform                            | Device, usability and measurement validation                              |

An observed anchor does not establish a vocal range. Physical validation and separate authorization are required before release.
