# Contributing

Use a feature branch and open a pull request against main. Read the product, architecture and measurement documents before implementation. Open an issue for larger scope or protocol changes and prefer focused PRs.

- Use Conventional Commits (feat, fix, docs, test, chore).
- Explain the user-facing change, relevant protocol changes and evidence of validation.
- Do not commit credentials, real learner data, personal recordings or training exports.
- Add tests for music math, randomized exercise generation, scoring and persistence.
- For audio changes, report actual browser/device checks and any limitations.
- Do not present demo data as real results or make medical claims.

Use Bun 1.4.4 and Node 24. Start with `bun install --frozen-lockfile` and `bun run dev`. Run `bun run format` before committing. Verify with `bun run check`, `bun run build`, `bun run test:e2e` and `bun run deploy:dry-run`. See [browser setup](docs/VALIDATION.md). Keep production deployments separate from PR validation.
