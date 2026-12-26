# Local exercise records v1

Web slice C supplies an isolated [store](../src/storage/exercises/store.ts) and [format validator](../src/storage/exercises/format.ts). [Production registrations](../src/storage/exercises/comparisons.ts) accept only the two [fixed D comparisons](WEB_SPEC_0.4-0.5.md#d--fixed-comparisons-in-memory). The adaptive experiment is separate and remains a proposal.

## Optional local access

- Complete a practice or assessment block at `/compare`. No exercise database access is required to play or see the result. The app takes a validated, immutable in-memory copy at completion with actual context sample rate, fixed master volume, UTC timestamps, monotonic duration, all responses and replay counts. Unverifiable timing or unavailable ID generation disables saving. No storage permission is retained.
- To save one result, inspect its details, check the independent local access box, preview the insert and confirm it. Reopening after a failure uses the same UUID and an entirely new review. A matching stored row is reported as already present. Different content under that ID blocks the operation.
- From History or comparison setup, open `/comparisons`, grant access and choose Read. Filter by exercise, pitch difference and mode. Each summary belongs to one completed block with its own conditions and descriptive Wilson limits. No pooling or trend inference. Export all or select visible rows for a separate download. Changing filters clears selection. A download request does not establish that a backup has been retained. Keep the original JSON private.
- Review restore additions and identical duplicates before confirming. Delete one reviewed attempt or confirm a clear of all comparison rows including hidden rows. Other training, settings and exchange are outside this scope. An invalid file, damaged row, future version or quota failure never triggers an automatic overwrite, migration or clear.
- Permission is transient. Cancel, change the file, filter or selection to dismiss a preview. Backgrounding, exit, volume changes and observed database changes invalidate outstanding actions. Unchecking permission also clears the displayed history. Each confirmation consumes its UI intent before asynchronous work. A revoked write is aborted while the transaction permits cancellation. A commit may already have won the race. Read again before retrying. A fresh transaction compares all reviewed rows. Cross-tab notifications carry no records and are advisory. An identical restoration between checks cannot be detected from content alone.
- The pitch contract reconstructs one supported difference from the first pair and checks every ratio and lower frequency against the unsigned 32-bit draw grid, allowing 16 times machine epsilon in relative error for cross-engine arithmetic. Exact envelopes, onset offsets, gains, sign counts and all gain cells are required. The amplitude contract requires both frequencies at 440 Hz and balanced opposite peak orders. Option zero means second tone higher for pitch or first amplitude larger for digital gain. Option one means the opposite. Imported keys, scores and free text are rejected. Structural validation cannot authenticate responses, the random source, timing, audibility or file provenance.

## Scope and privacy

| Scope               | Data and operations                                                                                                                                                                            |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Existing Web client | IndexedDB `pitchlab` v3 keeps Direction v1, vocal v2, settings and the existing exchange archive. History, backup, manual sync, import and clear continue to use their existing scope.         |
| Exercise records    | IndexedDB `pitchlab-exercises` v1 has one `attempts` store with a separate key per completed attempt. Selected and full exercise backups, restore, delete and clear affect only this database. |
| Apple               | Existing readers, exchange, local and cloud records have no dependency on this format.                                                                                                         |

The caller must generate a fresh cryptographically random UUID v4 for each completed attempt, retaining the same ID for an explicit retry. The reader enforces canonical spelling using 0–9 and a–f and the v4 variant. A UUID's randomness cannot be established by parsing it. There is no learner, account, installation or device ID. The closed fields exclude names, notes, credentials, raw audio, microphone data and pitch traces. There are no provider calls. Times and responses can be personal. Browser storage is origin-local, can be evicted and is accessible to code running on the same origin. A downloaded file is plain JSON and must be handled privately.

## Transfer and capacity

The envelope is `{format:"pitchlab-exercises",version:1,exportedAt,attempts}`. Accept only compact, round-trippable JSON emitted by the exercise exporter using UTF-8 without a BOM. Reject invalid encoding, escapes, duplicate keys, extra fields, noncanonical numbers, formatting whitespace and unknown versions. V1 uses only ASCII identifiers, the specified timestamps and fixed field names or enumerations. Preserve the original download without editing or reformatting it.

| Bound                               | Limit                                                                                            |
| ----------------------------------- | ------------------------------------------------------------------------------------------------ |
| Complete backup, including envelope | 2,097,152 bytes and 256 attempts                                                                 |
| One attempt                         | 65,536 bytes and 1–128 trials                                                                    |
| One trial                           | 1–32 events under the [bounded schedule](WEB_SPEC_0.4-0.5.md) and at most 32 practice replays    |
| Duration                            | At most 24 hours of monotonic elapsed time per attempt                                           |
| Protocol                            | Up to 40 characters from a–z, 0–9 and hyphens, starting with a letter. Integer version 1–65,535. |
| Application version                 | Three numeric components and an optional [writer suffix](#writer-versions).                      |

All limits apply together. The reader checks file size before reading, then bounds structure and array lengths before parsing. Every accepted write leaves room for one complete backup within the format limits. Browser quota may be lower. No automatic pruning takes place.

## Writer versions

Both comparison protocols preserve `appVersion` exactly, including legacy zero padding. Every numeric component has one to four ASCII digits. The wire limit remains 40 ASCII characters.

- Legacy `X.Y.Z` and `X.Y.Z-dev.N` accept leading zeros for compatibility.
- For `X.Y.Z-alpha.N`, `X.Y.Z-beta.N` and `X.Y.Z-rc.N`, each of X, Y, Z and N must be zero or 1–9999 without leading zeros. Only these lowercase channels are added. Reject build metadata, whitespace and other suffixes.

The version identifies the writer. It does not change the schema, scoring rules or protocol. Two records with the same attempt ID and different writer strings conflict, even if those strings differ only in padding.

**Roll out the compatible reader first.** Keep a verified bundle with this reader available for rollback before enabling a prerelease writer or importing a file containing the new forms. Refresh older tabs. A single confirmed import or save of such a row prevents older readers from opening or exporting the entire comparison store. If that happens, reopen the same origin with the compatible reader and check the records again. Never clear, convert or relabel records to regain access.

## Completed attempts

The row schema version is 1. Each attempt contains its UUID, protocol and application versions, practice or assessment mode, completed status, UTC start and end in millisecond ISO format, elapsed milliseconds, playback conditions, planned count and all ordered trials. Conditions fix A4 at 440 Hz, integer master volume at 1–100%, sample rate at 8,000–192,000 Hz and the uniform guess model over 2–32 alternatives. The number of correct answers, trial count and uniform chance are derived on read. No key or summary is imported.

Trial order starts at 1. A trial has its original sine event parameters, a zero-based response, response time in milliseconds, replay count, `valid: true` and `reason: null`. Assessments allow no replay. Reject omissions, aborted or invalid attempts, nonfinite values, impossible envelopes and total response plus playback time exceeding elapsed duration. Event validation uses the original digital peak before master scaling. UTC stamps must be ordered. A clock adjustment can make their difference diverge from the monotonic elapsed duration. Only monotonic time is used for the playback and response lower bound. Device audibility and wall-clock accuracy are outside this contract.

A trusted protocol registration must check the exact version's supported conditions, counts, stimulus relationships, order constraints, mode and replay rules, deriving each correct option from the stimuli. File input cannot register a validator. Additional conditions or non-choice tasks require a reviewed extension before use. The test pulse fixture is solely a storage example.

## Transactions and recovery

1. Validate and copy before writing. A save uses an insert and rejects a reused ID. Failed or uncertain saves require checking the store before retrying.
2. Review a validated snapshot. Export all or an explicit nonempty selection. Reject duplicate and absent selections. A damaged row, mismatched key, unrecognized layout or future database version blocks use without deleting or rewriting anything.
3. Validate the entire incoming file. Reject repeated IDs within it and conflicting records under an existing ID. Preview addition and exact-repeat counts without adding records. Reimporting an identical backup adds zero records.
4. Confirmation rechecks the exact stored snapshot in the same read-write transaction as the inserts. A changed snapshot requires fresh review. Delete and clear also require the reviewed snapshot. Abort on any enqueue, constraint, quota or transaction failure. Report success only after commit.
5. Roll back only to a bundle that accepts all [stored writer versions](#writer-versions). Leave the separate database intact.

See the [validation procedure](VALIDATION.md#exercise-record-isolation).
