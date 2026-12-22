# Apple parity milestones

Use the [Web-to-Apple inventory](WEB_PARITY.md), [measurement contracts](../MEASUREMENT.md), and [release evidence](BETA.md). Implementation is not hardware acceptance. Record the exact revision, fixture, and outcome for each slice. This roadmap is not approval to publish, capture real audio, or enable Apple account capabilities.

| Order | Slice | Dependency or acceptance gate |
| --- | --- | --- |
| H1 | Completed-history mode, interval and local completion-date filters; filtered device CSV/Markdown | Test reversed ranges, time zones and DST, matching rows, reset and export scope |
| H2 | Native record detail (round summaries and preserved imported Web answers); CSV/Markdown reports; explicit backup/restore remains follow-up | Version the format and define source fidelity; test conflicts and never coerce a native summary into a full Web session |
| H3 | Safe deletion and like-for-like trends | Review deletion per device/import/account. Add protocol version, ranges and signal level before grouping comparable trends; do not infer those fields for older summaries |
| T1 | Reference Explorer parity | C2–B6 native octave picker and chromatic grid; iPad uses the Web letter mapping on an Explorer-only focus target; physical keyboard, audible output and interruption acceptance remain follow-up |
| A0 | Native audio capture boundary | Define explicit microphone permission UX, AVAudioSession lifecycle, no background input/network/raw recordings and injectable provider. Test denial, revocation, interruption, route change, and cleanup before consented hardware testing |
| A1 | Live Pitch Monitor | A0; use Web reference vectors and validate sample rates, confidence, silence, clipping and latency without scoring |
| A2 | Voluntary Pitch Control | A1; port accepted exercise vectors and retain separation of practice and assessment |
| A3 | Vocal Pitch Matching | A1 and versioned native persistence; verify reference/input timing and preserve accepted scoring thresholds |
| A4 | Vocal history, reports and Web exchange | A2/A3, H2 and H3; verify schemas and provenance before reporting, syncing or comparing |
| C1 (parallel) | Native-only private iCloud candidate | Separate [developer scope](ICLOUD.md); fake account isolation/reconciliation tests before provisioning or account changes |
| C2 | Signed iCloud acceptance and release decision | C1 and explicit provisioning consent; isolated development container and two consenting test devices must prove convergence, offline retry, deduplication, and account-switch isolation. No Web or production resources |

## History semantics

Web filters stored start dates; Apple summaries don't retain that field. Apple uses stored completion dates and the local calendar, with inclusive start and end days. A reversed range produces no output; no matches are distinct from no history. Filters affect the view and eligible device CSV/Markdown, never synchronization or persisted records. Native summaries don't retain signal level, generator frequencies or trial details. Recent native scores therefore do not prove like-for-like improvement.
