# Local exercise records v1

Web slice C supplies an isolated [store](../src/storage/exercises/store.ts) and [format validator](../src/storage/exercises/format.ts). Only synthetic tests register a protocol. No production route opens the exercise store, imports exercise files or exposes an exercise Save action. No D protocol, threshold or scoring policy is enabled.

## Scope and privacy

| Scope               | Data and operations                                                                                                                                                                            |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Existing Web client | IndexedDB `pitchlab` v3 keeps Direction v1, vocal v2, settings and the existing exchange archive. History, backup, manual sync, import and clear continue to use their existing scope.         |
| Exercise records    | IndexedDB `pitchlab-exercises` v1 has one `attempts` store with a separate key per completed attempt. Selected and full exercise backups, restore, delete and clear affect only this database. |
| Apple               | Existing readers, exchange, local and cloud records have no dependency on this format.                                                                                                         |

A future caller must generate a fresh cryptographically random UUID v4 for each completed attempt, retaining the same ID for an explicit retry. The reader enforces canonical spelling using 0–9 and a–f and the v4 variant. A UUID's randomness cannot be established by parsing it. There is no learner, account, installation or device ID. The closed fields exclude names, notes, credentials, raw audio, microphone data and pitch traces. There are no provider calls. Times and responses can be personal. Browser storage is origin-local, can be evicted and is accessible to code running on the same origin. A downloaded file is plain JSON and must be handled privately.

## Transfer and capacity

The envelope is `{format:"pitchlab-exercises",version:1,exportedAt,attempts}`. Accept only compact, round-trippable JSON emitted by the exercise exporter using UTF-8 without a BOM. Reject invalid encoding, escapes, duplicate keys, extra fields, noncanonical numbers, formatting whitespace and unknown versions. V1 uses only ASCII identifiers, the specified timestamps and fixed field names or enumerations. Preserve the original download without editing or reformatting it.

| Bound                               | Limit                                                                                            |
| ----------------------------------- | ------------------------------------------------------------------------------------------------ |
| Complete backup, including envelope | 2,097,152 bytes and 256 attempts                                                                 |
| One attempt                         | 65,536 bytes and 1–128 trials                                                                    |
| One trial                           | 1–32 events under the [bounded schedule](WEB_SPEC_0.4-0.5.md) and at most 32 practice replays    |
| Duration                            | At most 24 hours of monotonic elapsed time per attempt                                           |
| Protocol                            | Up to 40 characters from a–z, 0–9 and hyphens, starting with a letter. Integer version 1–65,535. |
| Application version                 | Three numeric components with optional `-dev.N`, up to four digits per component                 |

All limits apply together. The reader checks file size before reading, then bounds structure and array lengths before parsing. Every accepted write leaves room for one complete backup within the format limits. Browser quota may be lower. No automatic pruning takes place.

## Completed attempts

The row schema version is 1. Each attempt contains its UUID, protocol and application versions, practice or assessment mode, completed status, UTC start and end in millisecond ISO format, elapsed milliseconds, playback conditions, planned count and all ordered trials. Conditions fix A4 at 440 Hz, integer master volume at 1–100%, sample rate at 8,000–192,000 Hz and the uniform guess model over 2–32 alternatives. The number of correct answers, trial count and uniform chance are derived on read. No key or summary is imported.

Trial order starts at 1. A trial has its original sine event parameters, a zero-based response, response time in milliseconds, replay count, `valid: true` and `reason: null`. Assessments allow no replay. Reject omissions, aborted or invalid attempts, nonfinite values, impossible envelopes and total response plus playback time exceeding elapsed duration. Event validation uses the original digital peak before master scaling. UTC stamps must be ordered. A clock adjustment can make their difference diverge from the monotonic elapsed duration. Only monotonic time is used for the playback and response lower bound. Device audibility and wall-clock accuracy are outside this contract.

A trusted protocol registration must check the exact version's supported conditions, counts, stimulus relationships, order constraints, mode and replay rules, deriving each correct option from the stimuli. File input cannot register a validator. Additional conditions or non-choice tasks require a reviewed extension before use. The test pulse fixture is solely a storage example.

## Transactions and recovery

1. Validate and copy before writing. A save uses an insert and rejects a reused ID. Failed or uncertain saves require checking the store before retrying.
2. Review a validated snapshot. Export all or an explicit nonempty selection. Reject duplicate and absent selections. A damaged row, mismatched key, unrecognized layout or future database version blocks use without deleting or rewriting anything.
3. Validate the entire incoming file. Reject repeated IDs within it and conflicting records under an existing ID. Preview addition and exact-repeat counts without adding records. Reimporting an identical backup adds zero records.
4. Confirmation rechecks the exact stored snapshot in the same read-write transaction as the inserts. A changed snapshot requires fresh review. Delete and clear also require the reviewed snapshot. Abort on any enqueue, constraint, quota or transaction failure. Report success only after commit.
5. Rollback restores the prior Web bundle and leaves the separate database in place. Never clear browser storage as part of rollback. Reopen with a compatible version to recover exercise records.

Before enabling a real Save action, require a separate protocol and privacy review. Label both scopes in History, export, import, delete, clear and sync. Provide selected and full downloads, restore preview, explicit confirmation and individual deletion. Keep failed saves visible for retry, warn before discarding unsaved work and never expose incomplete scores. See the [validation procedure](VALIDATION.md#exercise-record-isolation).
