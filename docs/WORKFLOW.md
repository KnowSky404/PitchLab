# Delivery and adoption

Reviewed [Manifest v1.1](https://github.com/KnowSky404/Manifest/blob/20de36d7a441687c6f0f282747d86b1c3d4b6f85/docs/AI_NATIVE_DEVELOPMENT_WORKFLOW.md). Reconcile explicitly on updates. No remote policy loading at runtime.

Apply the cumulative risk gates in AGENTS.md to the highest impact. Review security-sensitive changes at any level. Run CI and review in parallel. Inspect correctness, regressions, privacy, integrity and credential boundaries. Check completed reviews on the exact head and relevant base, including bot summaries, threads and requested changes. A reaction is insufficient. Batch fixes, test regressions, and record fixed, rejected or deferred findings with reasons. Count cycles across sessions. Never defer safety failures.

Use synthetic data locally. PRE is the isolated production bundle under local Wrangler with browser tests and fake providers. Compare the accepted tree, lockfile, configuration and build inputs with the integration result. Rerun affected checks on differences. Record evidence in the PR. Release manually per DEPLOYMENT.md after authorization. Verify the domain and behavior, retain the previous Worker version and recover data separately. Record lead time, check duration, rounds, acceptance, recoveries and failures in the PR when applicable.

## Adoption audit at bdcb8de

Only root AGENTS.md (2763 bytes) is automatically scoped to repo agents. On-demand references for maintainers and agents in bytes include README.md 4319, CONTRIBUTING.md 1020, docs/ARCHITECTURE.md 4374, DEPLOYMENT.md 1675, MEASUREMENT.md 5672, PRODUCT.md 5569, README.zh-CN.md 2464, ROADMAP.md 2778 and VALIDATION.md 2917. GitHub loads .github/pull_request_template.md (344) for authors. No nested agent files, repo skills, Cursor rules or active hooks found. Bytes proxy context cost. Preserve domain, privacy, license, authorization and human references. Replace obsolete future scaffolding language with actual check commands. Frozen installation, strict types, Biome, invalid input tests, scoring, migration and three-engine E2E enforce mechanical claims. Retain uncertain guidance.

PR #2 passed verify. Keep this always-on single gate, with read-only permissions, SHA-pinned actions, production audit, lockfile, timeout, same-PR cancellation and dry run. Preserve step outcomes in Actions, avoid publishing traces containing browser storage. No deploy secrets or production workflow. Owner action after confirming the check name: Settings → Rules → Rulesets → new branch ruleset for main, require PR and up-to-date verify, block force pushes/deletions, no bypass. Main was unprotected at audit. Check review completion manually, including security. Do not require impossible solo self-approval.

Desk checks: docs still run verify, UI needs remote review, feature needs PRE, credential changes need R3. Missing checks stop merge, three unresolved R3 rounds require arbitration. Base/runtime changes invalidate acceptance, identical inputs permit reuse. Resume by comparing .task and PR with Git and check SHAs. Revert the migration PR to recover prior CI.

Blinded evaluation staged, zero runs and no scores or exposure evidence. No isolated fresh harness with controlled disclosure and blinded judge available. Before pruning, use nine isolated same-model runs (three each full/domain/minimal, ten minutes each) on replay scoring, same protected contracts and independent hidden probes. Award two points each for replay identity, bounds, balance, omission handling and duplicate prevention. Any scoring or privacy regression is critical. Keep extra text only for a two-point median gain or critical protection. Record dispersion, time, cost and leakage before deciding. No uncertain instruction removed.

## Spec-driven coordination

The targeted release and coordination rules adopt Manifest at
[`7a08e93`](https://github.com/KnowSky404/Manifest/tree/7a08e933a59b5ef65061a83779473468bebb269a).
See the [release policy](RELEASING.md). This adoption does not replace stronger
controls or prune existing instructions. The historical inventory above is
retained as a snapshot; `apps/apple/AGENTS.md` is now scoped to native work.

Assign one lead and choose task complexity independently of risk: C0 one
obvious edit, C1 bounded single module, C2 multi-component feature, C3 migration
or cross-platform redesign. The lead may also cover product, architecture or
implementation, but not independent review of their own changes. Delegate
independent work for C2/C3 by default when supported and authorized; prefer
fresh QA or review work over concurrent overlapping edits. Record a sequential
fallback and any blocked independence gate.

- Product owns observable acceptance criteria and non-goals. Architecture owns
  the shared measurement, sync or fixture contract and dependency order.
- Web owns React, Web Audio and IndexedDB paths; Apple owns SwiftUI,
  AVFoundation, the app target and platform-local behavior. No backend role is
  required for the existing static architecture.
- A named contract owner writes shared schemas and vectors. QA writes
  synthetic regression tests, requests the exact browser/simulator/device
  needed, and marks missing coverage pending. Independent reviewers check the
  actual diff for regressions and privacy/security risk.

Before implementation, record spec revision, baseline SHA, worktree, scope,
non-goals, dependencies, one writer per file and stable acceptance IDs (for
example PL-AC-1). In the handoff record allowed writes, commitments, patch/SHA,
test evidence and blockers. Pause affected work when interfaces change;
integrate in dependency order. Associate each acceptance ID with pass/fail/
pending evidence from the final revision, not only the isolated worker branch.

### Coordination scenarios (desk simulations)

| Scenario                                                         | Expected decision                                                                                                                                    |
| ---------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| C0/R0 clarifies a training instructions typo                     | Lead works alone; review diff and run applicable docs/CI checks.                                                                                     |
| C2/R2 changes the shared pitch-direction exchange                | One contract owner freezes sample and acceptance IDs; Web and Apple implement in separate paths, QA verifies round trip against the integrated tree. |
| C3 migrates history when delegation is unavailable               | Record fallback, sequence schema, migration, implementations and verification; preserve independent and PRE gates.                                   |
| C0/R3 changes a CI credential constraint with author-only review | Keep integration blocked until independent and security review are obtained; no new credentials or permissions.                                      |

These scenarios illustrate the workflow; they are not runtime, hardware or
independent-review evidence. Keep metrics already captured with a PR; staged
ablation remains staged.
