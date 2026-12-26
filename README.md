# PitchLab

An open-source, data-driven ear training and vocal pitch practice platform.

[简体中文](docs/README.zh-CN.md) · [Product specification](docs/PRODUCT.md) · [Architecture](docs/ARCHITECTURE.md) · [Roadmap](docs/ROADMAP.md)

## Vision

Make musical perception and vocal pitch control learnable, measurable and accessible to beginners. PitchLab separates listening, note recognition and vocal production into independent exercises, with objective feedback and repeatable assessments.

## Platforms

This MIT-licensed monorepo keeps the Web app at the root. [PitchLab for Apple](docs/apple/DEVELOPMENT.md) lives in `apps/apple` and supports iPhone and iPad from iOS/iPadOS 18. Open `apps/apple/PitchLab.xcodeproj`, select **PitchLab** and run on a simulator. Choose a note in Tone Explorer or compare A4 with A5. Open Pitch Direction for ten practice pairs with replay or a twenty-pair assessment. History keeps completed scores locally across launches. Use [Manual sync](docs/apple/MANUAL_SYNC.md) for device-only scores via a dedicated secret Gist or HTTPS WebDAV file, separate from Web backups. [Optional private iCloud sync](docs/apple/ICLOUD.md) requires a configured build. In Training, [Pitch Monitor, Pitch Control and Vocal Pitch Matching](docs/apple/PITCH_MONITOR.md) request microphone access only after Start. Save a completed vocal summary explicitly to keep it on this device, outside sync. Review and export selected [vocal reports](docs/apple/WEB_PARITY.md#saved-vocal-reports) separately through Files. No audio is saved or sent. Hardware acceptance is pending.

Use [Pitch Direction exchange](docs/DIRECTION_EXCHANGE.md) to share completed rounds between Web and Apple. Web trials and Apple summaries keep their original detail.

Both clients test independent implementations against [shared numerical examples](shared/test-vectors/README.md).

## Web project status

The v0.1 MVP is live at [pitchlab.knowsky404.com](https://pitchlab.knowsky404.com). Physical audio verification remains pending. Switch between Simplified Chinese and English in Settings → Language.

| Module                          | Scope                                                   | Status                      |
| ------------------------------- | ------------------------------------------------------- | --------------------------- |
| Pitch Direction                 | Compare two tones: higher or lower                      | Implemented, v0.1           |
| Tone Explorer                   | Play notes and inspect pitch, octave and frequency      | Implemented, v0.1           |
| Pitch Monitor and Pitch Control | Live F0, comfortable anchors and five control exercises | v0.2, pending device checks |
| Note Identification             | Reference-assisted identification                       | v0.5 source, checks pending |
| Vocal Pitch Matching            | Microphone-based pitch feedback and correction          | v0.3, pending device checks |
| Training Analytics              | Local records, comparable metrics and export            | JSON, CSV and Markdown      |
| Pitch distance and intervals    | Compare gaps or name an ascending interval              | v0.5 source, practice only  |
| Beat and rhythm                 | Identify an early or late beat and compare patterns     | v0.5 source, practice only  |
| Melody imitation                | Further singing exercises                               | Planned                     |

In a local build, open **Interval practice** from Overview. Choose two or three distances, listen to a rising pair and check its name and size after answering. See the [Web practice protocols](docs/WEB_SPEC_0.4-0.5.md#g2--interval-practice) for listening cues and limits. The v0.5 source still awaits physical verification and release.

## Vocal training on the Web

Use HTTPS or localhost with Web Audio, AudioWorklet and microphone access. Open Pitch Monitor and choose Start microphone. Hum comfortably, pause, repeat and save a stable anchor if it feels natural. Forget it from the same page. Pitch Control trains changes of direction and steadiness without a target. In Pitch Matching, use headphones, choose a comfortable note or region, and hum after playback. Stop and rest for fatigue, hoarseness, discomfort or pain.

Guided practice shows signed corrections. Delayed practice reveals one result after five seconds. Unassisted assessment reveals three results together. See [measurement definitions](docs/MEASUREMENT.md) before comparing sessions. Audio stays on the device. Optional pitch traces and test conditions are included in records, exports and manual sync. History offers full or filtered JSON, JSON import, two CSV tables and a Markdown analysis report. Review notes before sharing. Upgrade all devices before syncing mixed records.

## Design principles

- Beginner-friendly; no prior music theory or absolute pitch required.
- Local-first audio processing and training storage; no account or audio upload required for the initial release.
- Distinguish practice (immediate feedback) from assessment (standardized conditions).
- Accessible, responsive interface for desktop and mobile browsers.
- Transparent metrics, no fabricated progress or diagnostic claims.

## Web development

Install Bun 1.4.4 and Node 24. No account or API key is needed.

```sh
bun install --frozen-lockfile
bun run dev
```

Open the printed localhost URL. Start with 音高辨别 → 练习模式 → 开始练习 for a ten-trial practice session. Choose 测评模式 for a twenty-trial assessment with delayed feedback. In 音符探索, click keys or play A W S E D F T G Y H U J from left to right. 音符探索 does not record sessions.

| Command                                             | Purpose                                               |
| --------------------------------------------------- | ----------------------------------------------------- |
| `bun run check`                                     | Non-mutating format, lint, strict types and Bun tests |
| `bun run format`, `bun run format:check`            | Write formatting or verify it                         |
| `bun run lint`, `bun run typecheck`, `bun run test` | Individual checks                                     |
| `bun run build`, `bun run preview`                  | Build and serve the static bundle                     |
| `bun run test:e2e`                                  | Build and test against local Wrangler with Playwright |
| `bun run deploy:dry-run`                            | Validate Workers Static Assets without publishing     |
| `bun run deploy`                                    | Publish manually only after release approval          |

Read [validation and device checklist](docs/VALIDATION.md) for browser prerequisites and [Workers deployment](docs/DEPLOYMENT.md) for credential handling. See [architecture](docs/ARCHITECTURE.md) and [measurement protocol](docs/MEASUREMENT.md).

Settings and records are scoped to a browser origin. Clearing site data or ending private browsing can erase them. Export JSON from history or settings before clearing storage. Optional [manual sync](docs/SYNC.md) supports secret Gists and WebDAV. No microphone, telemetry or external asset dependency is required. The app cannot verify audibility or measure calibrated loudness. Compare results under similar listening conditions.

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md). AI-assisted development: see [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE).
