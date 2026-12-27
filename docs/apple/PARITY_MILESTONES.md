# Apple parity milestones

Use the [current feature inventory](WEB_PARITY.md#listening-and-fixed-conditions) and [measurement rules](../MEASUREMENT.md) for acceptance. The numbered plan below records the earlier baseline at `5be2e8b1`. Its proposed steps are historical, not a current release checklist. Eight listening destinations and filtered fixed-level assessment evidence are now available in source. Hardware and distribution acceptance remain pending.

## Already in the native app

- [Explorer](../../apps/apple/PitchLab/Features/ExplorerView.swift) has the C2–B6 piano, adaptive grid and focused iPad shortcuts. Training opens at C4 and the Home octave exercise at A4, both idle. Settings includes an A4 audition, language, appearance, solfège, level, default practice difficulty and goal.
- [Pitch Direction](../../apps/apple/PitchLab/Features/DirectionView.swift) supports ten-pair practice and concealed twenty-pair assessment. History stores completed summaries. Explicit consent allows up to 50 complete answer sets per mode on this device. [Home](../../apps/apple/PitchLab/Features/PracticeGoalView.swift) checks the latest visible practice against the current goal and can show two to five verified same-condition practice scores in chronological order. [Recent activity](../../apps/apple/PitchLab/Features/RecentActivityView.swift) shows up to three eligible local sessions, a saved count and an unambiguous latest assessment. Two matching local practices that reach the goal can suggest the next smaller interval, or staying at 10 cents. [Comparison](../../apps/apple/PitchLab/History/PracticeComparison.swift) checks order, source, playback evidence and current visibility.
- [Foreground vocal training](PITCH_MONITOR.md) includes live Monitor, target bands and anchor, five Control motions and guided, delayed and unassisted Matching. [Vocal history](../../apps/apple/PitchLab/History/VocalHistory.swift) retains up to 50 explicitly saved completed summaries with selected trial metrics, targets and replay information. Vocal reports can filter whole sessions by measurable trial coverage and offer JSON, session and trial CSV, Markdown and confirmed row deletion.

## Internal acceptance scope

Use [one integrated candidate](BETA.md) for evaluation. Record the exact tree, review outcome, test evidence, approved signing configuration and build number. The last distributed build does not cover the new microphone features. Keep a separate decision for distribution. Do not describe partial interoperability as a complete backup.

| Area                | Available at the source baseline                                                                                                                                                               | Still to verify or build                                                                                               |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| Listening and voice | Explorer, Direction, foreground Monitor, Control, Matching and the eight listening destinations                                                                                                | Physical permission, accuracy, latency, reference isolation, route changes, spoken VoiceOver and interruption checks   |
| Progress            | Goals, activity, comparable scores, fixed-level evidence and opt-in vocal indicators                                                                                                           | Missing or simulated playback conditions, partial sessions and incompatible sources cannot establish a fixed group     |
| Stopped sessions    | Opt-in device Direction and [vocal checkpoints](PITCH_MONITOR.md#unfinished-vocal-exercises) without partial scores                                                                            | No unfinished vocal trial details, exports, cloud backup or resume                                                     |
| Files               | Five preferences, eligible completed Direction answers and Apple vocal summaries with separate consent. Completed Web rounds have their own local archives. Comparison blocks stay independent | Check physical Files handoff. No universal backup, partial trial recovery or Apple vocal-to-Web conversion             |
| Remote copies       | Explicit Gist ID, lookup and confirmed Apple backup creation, conditional WebDAV, separate opt-in private iCloud                                                                               | Check creation and recovery with a disposable provider before release. Recheck account isolation on authorized devices |

Read the current inventory for implemented recovery, backup and local clearing behavior. Use the next internal build to verify the combined candidate on iPhone and iPad only if the maintainer accepts the explicit remaining gaps. Otherwise keep the build on hold.

## Historical plan and acceptance

### 1. Recent activity and comparable Direction history

Start with [Web Dashboard](../../src/features/Dashboard.tsx) and [training analytics](../../src/domain/training/analytics.ts). Retain the recent activity scope and make group selection explicit before adding other intervals or modes. Do not conflate saved summaries with trial-backed results. Use recorded completion times on Apple. Web uses start times. Omit unavailable duration and never treat missing activity as zero.

For [longitudinal trends](../MEASUREMENT.md#trends-and-recommendations), retain two to five completed observations per exact protocol, mode, interval, app volume and gain group. Keep assessment separate. Web suggests the next smaller interval only when the latest two comparable practices both meet the current goal and a smaller interval exists. At 10 cents, acknowledge both successes and stay at 10. Preserve the single-round verdict. Do not change difficulty automatically or infer improvement, thresholds or equivalent loudness.

Keep `PracticeComparisonTests` and `DirectionPracticeGoalTests` for two hits, one miss, the smallest interval, ties, unknown evidence, changed volume, clear and account transitions. Never substitute an older pair for an unverified latest round.

### 2. Record lifecycle and vocal evidence

[Web Direction](../../src/domain/training/session.ts) distinguishes completed, abandoned, invalid and incomplete sessions. Apple retains [optional practice and assessment progress](WEB_PARITY.md#direction-lifecycle-and-optional-local-practice-checkpoints). Only complete Direction sessions can be scored. Only consented assessment status and counts with session metadata survive interruption. Answers stay out of recovery. Never reconstruct trial histories from legacy scores. Preserve [progress-only disclosure](../../src/storage/analysis.ts) in reports.

Keep these safeguards when extending recovery.

1. Keep the current explanations for invalid and abandoned attempts at the moment they end. A pending, interrupted pair remains an omission. A replay updates the same pair. Keep early results out of scored history.
2. Require new consent per mode and round for unscored progress, with separate bounded retention. Use a device-only, versioned progress record separate from score backups. The progress view needs a stable ID, mode, interval, start, elapsed time, status and counts. Never save an assessment answer or pitch in a partial record. Discard uncommitted input on opt-out. No automatic resume after relaunch.
3. Test failure after each checkpoint, before and after writing the final score. Match by ID and suppress duplicate progress when completion is confirmed. A score conflict must block reconciliation. Clearing progress must leave completed scores, imports and account rows unchanged.

Web also records vocal session status. For new opt-in vocal records, compare the [Web session fields](../../src/domain/vocal/session.ts) with native summaries. Optional setup includes target configuration, app volume and final input rates. [Optional local traces](PITCH_MONITOR.md#optional-local-pitch-traces) require separate consent before the round and at save. They are excluded from reports and sync. Missing evidence includes detector and scoring versions, effective input processing, signal level and user-described conditions. Leave unavailable fields unset and never store raw audio.

The completed round now shows the derived control start frequency, frame count, matching initial error, voiced in-tune fraction, qualification time and signed reduction when available. Do not promote a transient measurement into the saved schema without verifying opt-in, backward reads, deletion and export. Require a separate source version when extending the stored fields.

Test grouping by protocol, volume, capture, conditions and replay counts. For guided versus unassisted counts, match actual target, configuration and conditions. Exclude delayed, replayed and unmeasurable trials. Extend `VocalIntegrationTests`, `VocalReportTests` and [Web compatibility cases](../../tests/vocal-compat.test.ts) before comparing results.

### 3. Portable history and recovery

[Web History](../../src/features/History.tsx) supports all, filtered and single-session JSON plus import. [Apple Direction reports](../../apps/apple/PitchLab/History/HistoryReport.swift) export filtered device summaries as CSV, Markdown or JSON. Neither these nor vocal reports are restorable full sessions. Clearing local practice details preserves scores. Unify [source, mode, interval and local day filters](../../apps/apple/PitchLab/History/HistorySelection.swift) with module, motion, status, policy and protocol where recorded.

Define a versioned portable backup with stable IDs, source tags and explicit scope. Preserve Web trials and existing native summaries losslessly. Keep full sessions, score-only rows and settings distinct. Preview and validate imports before an atomic merge. Confirm deletions separately for local and imported records. Keep private account data outside these operations. Test repeated import, duplicate and conflicting IDs, malformed or oversized input, unsupported versions, old readers and rollback. Verify identical filters across reports, local-day boundaries, CSV formula protection and assessment concealment. Never invent trials or silently discard unsupported fields.

#### Acceptance for the existing offline transfer

1. Start with the established [Direction exchange](../../apps/apple/PitchLab/ManualSync/DirectionExchange.swift) only. Reuse canonical serialization and validation for completed Web trials and Apple summaries. Require a user-selected local file and explicit scope. Do not treat a report as a backup or infer support from a filename.
2. Read a bounded immutable copy of a coordinated file while access is granted. Reject unsupported envelopes, oversized unions, duplicate keys, dangling links, linked parents, path replacement and non-regular files. Do not reopen an untrusted path after preview. Discard on cancellation or scene exit.
3. Preview source counts, duplicates and destination without changing storage. Recheck destination revision and account visibility before commit. Reject conflicting IDs and stale snapshots as a unit. Use protected atomic writes followed by independent readback. Keep the prior known-good file until verification. Never copy account caches or pending uploads into this path.
4. Verify Web → Apple → Web and Apple → Web → Apple equality with synthetic files, repeated imports, cancellation, replacement during preview, interruption, storage failure, restart and old readers. Reject mixed vocal or preferences envelopes before changing either source. Introduce a separate multi-module contract only after a lossless reader exists on both platforms.

### 4. Provider interoperability after format validation

- [Apple manual transfer](MANUAL_SYNC.md) supports a secret Gist or HTTPS WebDAV. Keep `pitchlab-apple-history.json` for native summaries and [`pitchlab-direction.json`](../DIRECTION_EXCHANGE.md) for completed Web trial records and Apple summaries. Exchange imports stay outside native analytics.
- [Web sync](../SYNC.md) additionally supports Gist discovery, selection and upload-only creation. Apple supports optional [lookup](https://github.com/KnowSky404/PitchLab/pull/54) of existing dedicated files. New Gists are limited to Apple summaries. The Web backup format remains separate. The Web default `pitchlab.json` carries settings and sessions over Gist or WebDAV. Support Direction v1 and mixed or vocal v2 only after lossless round trips, including optional traces. Preserve existing v2 envelopes. Keep session-only `exportVersion` files separate from [`syncVersion` backups](../../src/storage/index.ts). Preserve the 950,000-byte Web sync cap and never overwrite a Web backup with native reports.
- Extend `ManualProviderTests`, `ExchangeTransferTests` and [Web sync tests](../../tests/sync.test.ts) using synthetic transports. Check ambiguous Gists, link-readable plaintext, stale previews, explicit consent, transient credentials, redirect refusal, strong WebDAV ETags, conditional writes and readback. Gist updates lack atomic compare-and-swap. Never retry uncertain writes blindly or propagate deletions.

#### Existing Gist selection and Apple backup creation

[Web backup discovery](../../src/storage/sync.ts) searches for the configured file and permits upload-only creation. [Web Direction exchange](../../src/storage/exchangeProvider.ts) still requires a dedicated existing Gist. [Apple providers](../../apps/apple/PitchLab/ManualSync/ManualProvider.swift) can find a dedicated Gist or use its ID for either scope. Keep explicit ID as the default. Discovery is optional and must never change the selected data contract.

1. Show the intended scope, exact filename and a notice that discovery reads Gist metadata. Require a deliberate action before sending a transient token. No token, response body or unrelated Gist metadata may survive dismissal, account changes or backgrounding.
2. Verify the authenticated owner. Request only fixed HTTPS GitHub API endpoints. Construct each next page locally. Never forward credentials to pagination links or raw URLs. Use a mobile budget of ten pages and 950,000 bytes per page. This is stricter than the Web limit. Treat incomplete pagination, duplicate or inconsistent candidates, truncated metadata, invalid owner data and parse failures as unknown results. Never infer absence on error.
3. Match a single dedicated, nonpublic file for the selected scope. Even with a single candidate, require explicit selection and re-authentication. Avoid exposing unrelated filenames or descriptions. Revalidate the Gist owner, visibility, canonical payload, byte limit and actual version before the existing preview. Keep incompatible or ambiguous files untouched.
4. The Apple backup flow offers creation after a complete search with zero candidates, on upload only. Require a second confirmation naming the exact plaintext file, source counts and link visibility. Verify the authenticated owner, source snapshot and empty search again immediately before one private POST. A read-only search or download must never create a Gist.
5. Verify the returned ID, owner, single-file name, nonpublic flag and exact bytes. Independently read back the same ID. On timeout, cancellation after dispatch, inconsistent content or an uncertain outcome, report uncertainty and require discovery before any further creation attempt. A second writer can race creation and updates. Discovery cannot guarantee uniqueness.
6. Test cancellation and retry boundaries, zero and multiple matches, wrong owner, public or multi-file responses, a forged pagination origin, stale selection, account changes and a committed write with lost response using only injected transport. These tests cannot authorize a live operation.

## Candidate handoff

1. Pin the merged tree and approved configuration. Compare its Apple and shared inputs with verified PRs and rerun integrated checks for changed inputs. Do not count a simulator result twice when reusing evidence.
2. On each temporary simulator use only marked synthetic or silent tests. Verify practice and assessment separation, import cancellation, duplicate suppression after relaunch, both existing manual provider paths, locale, contrast and large text. Keep screenshots and test results outside the tracked tree.
3. Inspect the unsigned optimized app for test hooks and check bundle ID, versions, permission strings and entitlements. An unsigned build cannot prove account provisioning. Stop before signing, upload or production access without explicit release authorization.
4. With separate device consent, verify upgrade retention, microphone routing, physical audio and private sync as described below. A build may enter internal evaluation only after review of the exact remaining risks. Do not mark it feature-complete based on a distribution decision.

## Independent internal acceptance gates

Follow the [review workflow](../WORKFLOW.md) and [native validation plan](../VALIDATION.md#native-apple) on the exact integrated candidate. Run host vectors, then synthetic input and marked silent UI cases on both simulator families. Separately authorize physical tests for playback, keyboard, VoiceOver, localized microphone permission, denial, revocation, routes, interruptions, latency, cleanup and no automatic restart. Verify that no audio is saved or sent. Only foreground Monitor, Control and Matching may request the microphone after Start.

Standard Release is offline by default. Private iCloud requires a dedicated authorized build and explicit consent. Only eligible new Direction summaries may sync to iCloud. Never expose account caches or queues through reports, providers or portable archives. Verify [two-device isolation](ICLOUD.md#signed-two-device-acceptance), retry and deduplication in Development and separately on the approved Production TestFlight build.

Builds 6 and 8 are historical. Build 12 cannot be reused. Verify a fresh build number, signing, entitlements, privacy report, compliance and recovery plan before an authorized internal-only upload. Development and Production require separate consent and isolated queues. Recheck upgrade and retention on the processed build. Stop rollout on safety or data integrity failures. Reverting code cannot undo remote writes or restore deleted records. No approval for external testing, schema promotion or release is implied.
