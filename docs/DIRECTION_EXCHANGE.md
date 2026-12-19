# Pitch Direction exchange v1

## Share a completed round

| Client         | Entry point                                                  | File                          |
| -------------- | ------------------------------------------------------------ | ----------------------------- |
| Web            | Settings → Manual sync → Exchange Pitch Direction with Apple | `pitchlab-direction.json`     |
| iPhone or iPad | Settings → Exchange with Web                                 | `pitchlab-direction.json`     |
| Web backup     | [Manual sync](SYNC.md) with the exchange box unchecked       | `pitchlab.json` by default    |
| Apple backup   | [Manual sync](apple/MANUAL_SYNC.md)                          | `pitchlab-apple-history.json` |

Choose a separate trusted destination on both clients. Keep a separate copy of existing files. Never repurpose, rename or combine the two ordinary backups. Both remain supported. No migration runs.

1. Choose a provider and enter credentials for this operation. Preview reads from the provider. The browser asks before sending credentials. Verify the destination before proceeding.
2. On the source, preview an upload. Check the local, remote and new counts, the kinds of records and any unsupported Web rows. Confirm to add missing records to the remote file. Upload sends the union, including previous imports, and verifies the result. It leaves device history unchanged.
3. On the destination, preview a download, then confirm. Open **History → Shared Pitch Direction**. Check the source label, date, mode, difficulty and number correct. The shared view shows scores. Web trial detail stays intact for re-export. It is never synthesized for Apple summaries.
4. Reverse the transfer if the other device has additional rounds. Repeating a transfer adds no duplicates. A new upload can carry previous imports to another provider. No automatic or background exchange, delete propagation or credential persistence.

### Dedicated destinations

- **GitHub** requires an explicit ID for an existing secret Gist owned by the authenticated user. Use a token with appropriate Gist access. The only file must be `pitchlab-direction.json`. The empty file template is `{"entries":[],"format":"pitchlab-direction","version":1}`. Anyone with the link can read plaintext and prior revisions. Never change visibility or write concurrently. The clients check the owner, visibility and bytes before PATCH and verify the result with another GET. GitHub cannot prevent changes between those requests. Use one writer at a time.
- **WebDAV** requires a trusted HTTPS folder and Basic authentication, preferably an app password. Follow the [Apple URL restrictions](apple/MANUAL_SYNC.md#choose-a-destination) using the exchange filename. For Web also allow CORS on GET, PUT, OPTIONS and 404, permit Authorization, Content-Type, If-Match and If-None-Match, and expose ETag. Only an empty 404 permits conditional creation. Otherwise pre-provision the empty file. Updates require a strong ETag and a server that honors conditional PUT. Both clients verify bytes with a GET.
- Both providers store plaintext. Use synthetic data for tests. No redirects, discovery, raw file links or automatic retries. On an uncertain write, inspect the destination and its revisions before retrying. On a stale preview or conflict, check both copies and start another preview. Cancellation cannot recall a submitted write.

## Data and compatibility

Only **completed** Pitch Direction v1 practice and assessments are eligible. Never transfer unfinished rounds, vocal sessions, traces, standalone preferences, raw audio, account identifiers or [CloudKit](apple/ICLOUD.md) cache and pending rows. Web volume and protocol metadata **within a session** remain part of its measurement conditions. Apple includes existing device-only history and Apple-only manual imports. An in-flight account eligibility check or account-file ID collision blocks exchange, including collisions with signed-out archives.

The [shared synthetic file](../shared/test-vectors/direction-exchange-v1.txt) is an executable wire example. UTF-8, no BOM, at most 950,000 bytes and 5,000 unique entries including the union. Use compact JSON in the exact order shown by the template. Only final CR/LF characters are optional. Sort entries by ASCII identity. Each entry has exactly `kind`, then `source`, a string containing one immutable canonical JSON record. Keeping source bytes avoids changing floating-point values or filling missing fields on another platform.

- `web-trials` contains the exact compact `JSON.stringify(parseSession(record))` representation, including the original session and trial IDs, timestamps, all protocol fields, gain, volume, timings, responses, replays, correctness and validated summary. Completed sessions must satisfy the [Web protocol](MEASUREMENT.md#pitch-direction-v1). Session ID and app version use 1–128 ASCII letters, digits, dots, underscores or hyphens. Times are UTC with three fractional digits, years 2000–2099. Web reports a count of completed legacy records whose stored fields cannot be preserved exactly. They stay local and are never silently repaired for exchange.
- `apple-summary` contains the six [Apple summary fields](apple/MANUAL_SYNC.md#file-contract-and-isolation) in sorted key order with uppercase hyphenated UUID. Mode implies ten or twenty answers. There is no per-trial history, reaction time or voice data.
- Use the original ID as the identity key. For comparison only, normalize hyphenated UUIDs and 32 hex digits to uppercase hyphenated UUIDs. Keep all other IDs case-sensitive. Reject unknown fields, variants, versions, duplicate keys or IDs, malformed numbers, inconsistent scores, truncation and old backup envelopes. Only identical kind and source can share a key across copies. Conflicts abort the operation.

## Local storage, rollback and acceptance

Apple writes one protected snapshot of additions under `PitchLabHistory/manual/pitchlab-direction.json`, separate from device, iCloud and Apple-only files. Web uses the `pitchlab-direction-v1` key in the existing IndexedDB v3 key-value store `settings`, in a transaction with `sessions`. Preferences remain at `user`. Both clients revalidate the local snapshot at confirmation and re-read the remote before download. A failed local commit preserves the original copy.

Exchanged records are displayed separately and stay out of ordinary analytics and backup exports. An identical Web session explicitly restored through the original Web import becomes a normal session and loses its redundant shared copy. Web **Clear** removes shared history too. Earlier clients can still read their original data but cannot see or clear the new shared archive. Preserve both local and remote copies across rollback. Rolling back code does not undo a transfer.

Run `bun test tests/exchange.test.ts tests/exchangeProvider.test.ts tests/storage.test.ts`, `bun run test:e2e` and the [Apple simulator suite](apple/DEVELOPMENT.md#command-line) from a full checkout. Tests exercise synthetic Gist and WebDAV, canonical re-export, cancellation, identity isolation, old readers, repeated imports, conflicts and preservation of vocal data and preferences. No actual provider permissions, two-device network behavior or production signing are verified by these tests.

Only a missing local archive key means no shared archive exists. A present non-text value, including stored `undefined`, blocks exchange preview, confirmation, Web restore and deletion. Keep browser storage intact. Check that a first download succeeds with a missing key and that a damaged value appearing after preview survives confirmation unchanged alongside the original Web records.

Web restore and JSON import reject the whole batch if different spellings of one UUID occur in the backup, in local history or across both. This also applies without a shared archive. If local aliases already exist, keep browser storage intact. Export readable Web records and any available shared original separately. Retain the originals and verify a trusted, conflict-free backup in a separate clean browser profile before deciding which copy to use. Export can omit unreadable rows. No automatic repair or deletion takes place.

### Web deletion and recovery

Confirming a single deletion covers the selected Web record and an identical local shared copy. Confirming Clear covers all local sessions and the shared archive. Neither operation deletes remote files or preferences. The browser checks the reviewed session list and original archive again in one write transaction. Changes, conflicting identities or unreadable shared content block deletion. Clear also stops if any Web record was skipped. Reload and review the new state before trying again. A list refresh failure after a committed deletion is reported separately.

In Settings, explicitly download Web JSON and the original shared archive separately. Web JSON contains readable ordinary sessions. The private original (.bin) contains the exact UTF-8 representation of the stored shared text, including any final line endings. It may contain full trials. Keep both files private. If the original cannot be represented losslessly or has changed, download stops. Keep the browser data intact. Clicking download does not establish that the files were saved, valid or recoverable.

Verify copies in separate clean storage. Import Web JSON explicitly. Only a validated v1 original can serve as input to the existing exchange preview through a dedicated destination. The original is not a Web JSON backup. There is no automatic import, in-place archive repair or replacement. Keep damaged or conflicting originals for independent recovery. Never overwrite a provider file to try a repair.
