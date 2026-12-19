# Delivery and adoption

Reviewed [Manifest v1.1](https://github.com/KnowSky404/Manifest/blob/20de36d7a441687c6f0f282747d86b1c3d4b6f85/docs/AI_NATIVE_DEVELOPMENT_WORKFLOW.md). Reconcile explicitly on updates. No remote policy loading at runtime.

Apply the cumulative risk gates in AGENTS.md to the highest impact. Review security-sensitive changes at any level. Run local verification and independent local and remote reviews in parallel. Require both reviews to pass on the exact PR head against the current base before merging. Do not trigger or wait for PR CI. Inspect correctness, regressions, privacy, integrity and credential boundaries. Check completed reviews on the exact head and relevant base, including bot summaries, threads and requested changes. A reaction is insufficient. Batch fixes, test regressions, and record fixed, rejected or deferred findings with reasons. Count cycles across sessions. Never defer safety failures.

Use synthetic data locally. PRE is the isolated production bundle under local Wrangler with browser tests and fake providers. Compare the accepted tree, lockfile, configuration and build inputs with the integration result. Rerun affected checks on differences. Record evidence in the PR. Release manually per DEPLOYMENT.md after authorization. Verify the domain and behavior, retain the previous Worker version and recover data separately. Record lead time, check duration, rounds, acceptance, recoveries and failures in the PR when applicable.

## Before merge

Record the exact head, current base, integration tree and observed outcomes in the PR. Recheck these revisions before merge. If either revision changes, refresh both reviews and verify the new candidate. Runtime changes invalidate acceptance. Reuse results only for identical inputs. For documentation alone, inspect the diff and affected references. For trigger and policy changes alone, compare parsed workflow YAML and the complete diff against the base, checking event coverage, permissions, jobs and commands. Retain the R3 review and recovery requirements.

For Web or shared changes, use a clean checkout of the exact head in a supported Codex Cloud environment with Node 24 and the Bun version pinned in package.json. Run the following locally before merge with synthetic data and no production credentials.

1. Run `bun install --frozen-lockfile`, then `bun run check` (format, lint, strict types and unit tests), `bun audit --production` and `bun run build`.
2. For affected browser behavior, follow [browser setup](VALIDATION.md), including the Firefox audio clock. Run `bun run test:e2e` against the local bundle in Chromium, Firefox and WebKit. Record each engine's result. Mark missing, blocked or failed applicable runs **HOLD** until they pass. Unit tests and test discovery cannot establish browser acceptance.
3. Run `bun run deploy:dry-run` to validate packaging locally. Deployment requires separate authorization.

The hosted Web `verify` job runs only on pushes to main. Keep read-only permissions, pinned actions, the frozen install, audit, timeout, browser tests, dry run and step outcomes. Keep deployment credentials and browser traces out of CI. Apple verification remains manual.

## Adoption audit at bdcb8de

Only root AGENTS.md (2763 bytes) is automatically scoped to repo agents. On-demand references for maintainers and agents in bytes include README.md 4319, CONTRIBUTING.md 1020, docs/ARCHITECTURE.md 4374, DEPLOYMENT.md 1675, MEASUREMENT.md 5672, PRODUCT.md 5569, README.zh-CN.md 2464, ROADMAP.md 2778 and VALIDATION.md 2917. GitHub loads .github/pull_request_template.md (344) for authors. No nested agent files, repo skills, Cursor rules or active hooks found. Bytes proxy context cost. Preserve domain, privacy, license, authorization and human references. Replace obsolete future scaffolding language with actual check commands. Frozen installation, strict types, Biome, invalid input tests, scoring, migration and three-engine E2E enforce mechanical claims. Retain uncertain guidance.

PR #2 passed verify under the earlier automatic PR policy. The local verification policy above supersedes the earlier recommendation to require a hosted PR check. Block merge if local evidence is missing or either review has yet to pass. Keep the recommendations to require a PR, block force pushes and deletions, and prohibit bypasses. Check review completion manually, including security. Do not require solo self-approval. Three unresolved R3 rounds require arbitration. Resume by comparing .task and PR records with Git revisions and the reviewed tree. Revert the trigger and policy change together to restore automatic PR checks.

Blinded evaluation staged, zero runs and no scores or exposure evidence. No isolated fresh harness with controlled disclosure and blinded judge available. Before pruning, use nine isolated same-model runs (three each full/domain/minimal, ten minutes each) on replay scoring, same protected contracts and independent hidden probes. Award two points each for replay identity, bounds, balance, omission handling and duplicate prevention. Any scoring or privacy regression is critical. Keep extra text only for a two-point median gain or critical protection. Record dispersion, time, cost and leakage before deciding. No uncertain instruction removed.
