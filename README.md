# PitchLab

An open-source, data-driven ear training and vocal pitch practice platform.

[简体中文](docs/README.zh-CN.md) · [Product specification](docs/PRODUCT.md) · [Architecture](docs/ARCHITECTURE.md) · [Roadmap](docs/ROADMAP.md)

## Vision

Make musical perception and vocal pitch control learnable, measurable and accessible to beginners. PitchLab separates listening, note recognition and vocal production into independent exercises, with objective feedback and repeatable assessments.

## Project status

The MVP is live at [pitchlab.knowsky404.com](https://pitchlab.knowsky404.com). Physical audio verification remains pending. Switch between Simplified Chinese and English in Settings → Language.

| Module                         | Scope                                                         | Status                 |
| ------------------------------ | ------------------------------------------------------------- | ---------------------- |
| Pitch Direction                | Compare two tones: higher or lower                            | Implemented, v0.1      |
| Tone Explorer                  | Play notes and inspect pitch, octave and frequency            | Implemented, v0.1      |
| Note Identification            | Reference-assisted identification; optional unreferenced mode | Planned, v0.2          |
| Vocal Pitch Matching           | Microphone-based pitch feedback and correction                | Planned, v0.3          |
| Training Analytics             | Local records, comparable metrics and export                  | Basic features in v0.1 |
| Rhythm, intervals and melodies | Further ear and singing exercises                             | Planned                |

## Design principles

- Beginner-friendly; no prior music theory or absolute pitch required.
- Local-first audio processing and training storage; no account or audio upload required for the initial release.
- Distinguish practice (immediate feedback) from assessment (standardized conditions).
- Accessible, responsive interface for desktop and mobile browsers.
- Transparent metrics, no fabricated progress or diagnostic claims.

## Development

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
