# PitchLab

An open-source, data-driven ear training and vocal pitch practice platform.

[简体中文](docs/README.zh-CN.md) · [Product specification](docs/PRODUCT.md) · [Architecture](docs/ARCHITECTURE.md) · [Roadmap](docs/ROADMAP.md)

## Vision

Make musical perception and vocal pitch control learnable, measurable and accessible to beginners. PitchLab separates listening, note recognition and vocal production into independent exercises, with objective feedback and repeatable assessments.

## Project status

Early planning and repository bootstrap. The application is not implemented or deployed yet.

| Module | Scope | Status |
| --- | --- | --- |
| Pitch Direction | Compare two tones: higher or lower | Planned, v0.1 |
| Tone Explorer | Play notes and inspect pitch, octave and frequency | Planned, v0.1 |
| Note Identification | Reference-assisted identification; optional unreferenced mode | Planned, v0.2 |
| Vocal Pitch Matching | Microphone-based pitch feedback and correction | Planned, v0.3 |
| Training Analytics | Local records, comparable metrics and export | Planned, incremental |
| Rhythm, intervals and melodies | Further ear and singing exercises | Planned |

## Design principles

- Beginner-friendly; no prior music theory or absolute pitch required.
- Local-first audio processing and training storage; no account or audio upload required for the initial release.
- Distinguish practice (immediate feedback) from assessment (standardized conditions).
- Accessible, responsive interface for desktop and mobile browsers.
- Transparent metrics, no fabricated progress or diagnostic claims.

## Development

The proposed stack is TypeScript, React, Vite, Bun and Web Audio API. See [architecture](docs/ARCHITECTURE.md). Runnable setup commands and dependency lockfiles will be introduced with the first implementation PR.

Contributions: see [CONTRIBUTING.md](CONTRIBUTING.md). AI-assisted development: see [AGENTS.md](AGENTS.md).

## License

[MIT](LICENSE).
