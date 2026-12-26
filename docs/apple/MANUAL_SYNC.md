# Manual sync for Apple history

## Transfer scores between iPhone and iPad

Open **Settings → Manual sync**. Select GitHub Gist or WebDAV. Use a dedicated destination that you control. Back up any existing remote file separately. The file is plaintext. HTTPS protects it in transit. Anyone with the link to a secret Gist can read it and its earlier revisions.

1. On the source device, enter the destination and credentials and choose **Preview upload**. Preview sends credentials and reads the destination. It never sends local scores or writes a file.
2. Check the exact address, device and remote counts, number of additions and any creation warning. Cancel to discard the preview. **Confirm upload** sends the union of both sets to the destination. Zero additions require no write.
3. On the other device, use the same destination and **Preview download**. Confirm to add missing scores to History after another read. A download leaves the remote file untouched.
4. If both devices had unique scores, download once on the original source after the other device uploads its additions. Work with one writer at a time. A transfer never propagates deletions. Old scores can reappear.

Training is offline-first. There is no automatic transfer. The app keeps credentials in memory for this operation only. Cancelling, completing, leaving the page or losing scene activity clears the form and discards the preview. Cancelling cannot recall a request already sent. Never put credentials in URLs, screenshots, issue reports or test data.

## Choose a destination

**GitHub.** Use the ID of an existing secret Gist owned by the authenticated user and a token with appropriate Gist access. The only file must be `pitchlab-apple-history.json`. To initialize an empty file, use the template below. To look up a Gist instead, leave the ID blank and use the explicit search below. Only the separate [new backup flow](#create-an-apple-backup) can create a Gist. It checks the user and Gist at `https://api.github.com`, rejects public, truncated, multi-file and wrong-owner responses, and ignores raw content links. Before PATCH it repeats the ownership, visibility and byte checks. It verifies the response and reads the file back. GitHub offers no atomic compare-and-swap here. A concurrent edit or visibility change between checks can still lose or expose data. Do not change visibility or edit concurrently.

**WebDAV.** Use the final trusted HTTPS folder URL, username and preferably an app password for Basic authentication. The app appends the fixed filename or accepts the exact file URL. Use an ASCII DNS name or canonical IPv4 address, optional port, and simple path segments containing letters, digits, `-`, `_`, `.` or `~`. Use a trailing slash for folders with dots. No credentials, queries, fragments, percent escapes, dot segments or other JSON names. The server must honor conditional PUTs. Existing files need a strong ETag for `If-Match`. An empty 404 allows creation with `If-None-Match: *`. For servers returning a login page or error document, check access and pre-provision the empty file separately. Conflicts (409/412) require a new preview. A successful PUT must return 200, 201 or 204 with an empty body or a matching representation where allowed, followed by an exact GET readback.

Both paths use ephemeral HTTPS sessions, system server trust, no redirects, no cookie jar, credential storage or response cache, and no application retries. Request and resource timeouts are 20 and 45 seconds. An ambiguous write or mismatched readback is unverified. Inspect the remote copy and revisions before starting another preview. Never retry blindly.

## Create an Apple backup

With at least one eligible device score, choose Apple history and GitHub, leave the ID empty and use **Preview a new secret Gist**. This reads the authenticated profile ID and lists Gists within the lookup limits below. It sends no scores. An incomplete or malformed listing or the same filename even in a public or multi-file Gist blocks creation. Use lookup or an explicit ID for an existing backup.

Check the GitHub account ID, file name, score count and visibility. Anyone with a link can read the plaintext and revisions. Cancel to discard the proposal. **Create and upload once** repeats the profile and listing checks and compares the device backup bytes to the preview. One POST requests a nonpublic Gist containing only `pitchlab-apple-history.json`. The app checks the response, account and a separate readback before showing a verified ID. Enter the token again for a later transfer. This path excludes the Direction exchange, Web restores, vocals, settings and account-only records.

An interrupted or ambiguous write may have succeeded. Search again and inspect existing backups before considering another upload. Never repeat a write blindly. Listing and creation are separate operations. A concurrent writer, pagination changes or delayed visibility can still cause duplicates. Use one writer at a time.

## Optional Gist lookup

In Manual sync or Exchange with Web, leave the ID blank, enter a token and tap **Find existing secret Gists**. Only this action requests the GitHub profile and Gist list. GitHub can return unrelated metadata. The app keeps no search history and shows only IDs for nonpublic, single-file candidates with the exact selected filename. It does not fetch file contents during lookup. Choose an ID even for one result, then enter a token again to preview. The existing preview verifies the current owner, visibility, filename and actual payload. Lookup never starts a transfer, creates files or chooses a result automatically. To stop, cancel or leave the screen. Inactivity discards credentials and results. Treat IDs as private links.

Lookup checks authenticated identity before and after listing. It uses only fixed GitHub GET destinations, never follows Link or Location URLs, and limits each list response to 950,000 bytes and the search to ten pages of thirty. A full tenth page without a verified last-page marker, ambiguous pagination, truncated private metadata, repeated IDs, account mismatch, cancellation or error cannot establish absence. Concurrent changes can shift pages. Use the explicit ID if lookup fails or omits a candidate. Do not create a second backup based on a search result alone.

For offline acceptance use the simulated transport in GistSearchTests and GistSearchUITests. Check multiple results, account changes, bad pagination, credential clearance, background cancellation and explicit ID entry. Revert lookup without migrating files or affecting existing manual transfers. No live provider or hardware verification is implied.

## File contract and isolation

```json
{ "entries": [], "format": "pitchlab-apple-history", "version": 1 }
```

The v1 file uses ASCII JSON, integer literals, no escapes or BOM, at most 950,000 bytes and 5,000 unique entries including the union. Each completed [Pitch Direction](../MEASUREMENT.md#native-round-lifecycle) entry contains exactly these fields.

| Field         | Meaning                                                             |
| ------------- | ------------------------------------------------------------------- |
| `version`     | 1                                                                   |
| `id`          | Stable UUID, emitted in uppercase with hyphens                      |
| `completedAt` | UTC Unix milliseconds from 2000 inclusive to 2100 exclusive         |
| `mode`        | `practice` or `assessment`                                          |
| `level`       | Difference in cents, one of 1200, 700, 400, 200, 100, 50, 25, 10    |
| `correct`     | Integer from 0 through 10 in practice or 0 through 20 in assessment |

Reject unknown versions or fields, repeated keys or IDs within one input, malformed rows and conflicting values for an ID. Identical IDs with equal values across copies count once. Independent rounds with the same score keep separate UUIDs. Local changes invalidate confirmation. Download rechecks remote bytes and ETag and atomically replaces one protected snapshot of imports under `PitchLabHistory/manual`. The app retains original device files and excludes the import directory from device backups. A previous build cannot display the imported snapshot. Preserve it across rollback. Removing the app can lose local history. Remote revisions and credentials must be managed separately at the provider.

The eligible set is device-only completions plus previous manual imports. No preferences, account identifiers, audio, trials, [CloudKit](ICLOUD.md) cache or pending account uploads. Identity checks in flight block a transfer and account UUID collisions are rejected even after sign-out. Downloads never enroll in iCloud. A subsequent manual upload can include imported scores, including when changing providers.

The [Web sync format](../SYNC.md) uses `pitchlab.json` by default. Web v1 carries settings and full direction trials. Web v2 can also include vocal records and traces. Never reuse a Web destination or rename a Web backup. Both envelopes are rejected. For completed Pitch Direction records use [Settings → Exchange with Web](../DIRECTION_EXCHANGE.md) and a separate destination. Shared imports stay out of this Apple-only backup.

## Verification

Run the [simulator suite](DEVELOPMENT.md#command-line). The Settings UI test injects a synthetic provider in a Debug simulator with an isolated UUID history and a visible simulation label. It previews, cancels, imports a Gist row, uploads it to simulated WebDAV, verifies readback and opens History. GistCreationUITests separately uses an empty mock listing, cancels one proposal, confirms another and finds the resulting ID. Unit tests cover ambiguous POST outcomes, changed owners, stale device bytes, malformed input, stale snapshots, interrupted transfers, account boundaries and recovery. These checks exercise no live provider. Actual provider permissions, ETag enforcement, TLS and cross-device acceptance need a separate authorized test with disposable resources and synthetic scores.

## Save a Direction exchange file

Choose **Settings → Export Pitch Direction exchange**. Review the counts of Apple summaries and Web trial records. This uses the complete eligible [Direction exchange](../DIRECTION_EXCHANGE.md) selection, including earlier confirmed imports. History filters do not apply. Private iCloud rows, pending uploads, local Apple trial details, vocal records, preferences and credentials are excluded. Unreadable data, an empty selection or a changed snapshot blocks handoff.

**Continue to Files** gives the system picker a plaintext copy. Choose a new destination that you trust. The selected Files provider may sync it. Do not replace an existing remote file through Files, which cannot perform the provider conflict checks. No provider credentials are requested. This copy uses the v1 exchange contract, not the training report, Apple backup or Web backup contract. Use manual transfer for provider merges. Use the separate file import below for a saved Direction exchange.

For isolated acceptance, run DirectionFileReviewTests alongside the Direction exchange, manual transfer and account-isolation suites. Verify a mixed fixture round-trips without changing stored rows and a stale score or late account collision prevents handoff. In DirectionFileTests, use the mock provider, relaunch, review both counts, cancel the alert, reopen, continue to the system picker and cancel without saving. Verify a fresh review is available. Check both languages and text sizes on temporary simulators. Real destination behavior requires separate authorization. Removing the export action does not change history or remove copies already saved.

## Import a Direction exchange file

Under **Settings → Import Pitch Direction**, choose one local copy of the canonical exchange. A Files provider can independently fetch its files. PitchLab requests no provider credentials and never contacts a server for this operation. Do not select a report, a native-only backup, a Web settings backup or a Web session export.

Review the immutable snapshot before adding new rounds. An identical ID and content already present adds nothing. Duplicate IDs within the file, invalid sessions, overlapping account IDs, unsupported versions and conflicts reject the entire operation. Both the file and merged selection must fit 950,000 bytes and 5,000 rows. Cancel or leave the page to discard a preview. Select again if the original changes. Confirmation imports exactly the reviewed snapshot. Changes to eligible local history require another preview.

New rows appear in Shared Pitch Direction. They stay separate from device scores and account archives. Future explicitly confirmed manual exchange uploads can include them. The existing protected archive format is unchanged. Older exchange-capable clients can read the same rows. This is an additive merge with no undo operation. Keep your own export before importing. A binary rollback alone will not undo imports.

Use DirectionFileInputTests and DirectionFileImportTests for synthetic selection and identity checks, links, malformed data, restart, account collisions, stale previews and duplicate behavior. Test cancellation in the simulator with an empty temporary Files location. Verify real provider access and file protection separately before distribution.

## Apple score backups in Files

Open **Settings → Apple score backups** with healthy local history and iCloud sync off. **Review backup** counts completed native Pitch Direction summaries on this device, including past Apple backup imports. **Continue to Files** provides a plaintext `pitchlab-apple-history.json` v1 copy with stable IDs, completion dates, modes, intervals and scores. Choose a new file on this device. Your selected Files destination may sync copies. Files does not offer provider conflict detection. Never replace a remote backup through Files.

**Choose a backup to restore** reads the selected document once. Review the new and duplicate counts. **Add new scores** adds only missing summaries to device history. A later manual upload or report can include these scores, and Home can show them. No automatic upload, deletion or bulk undo. An identical ID and score is a duplicate only if all fields match. A conflicting ID invalidates the whole operation. A shared-only row cannot be promoted by matching its ID. Cancel or leave the page to discard a review before confirmation. Leaving the active scene also discards an unconfirmed review.

Only the existing Apple v1 format is accepted, with up to 5,000 scores and 950,000 bytes for the document and merged result. Reports, Web backups and exchange envelopes are incompatible. This flow excludes answers, timing, unfinished sessions, shared records, private account history, pending uploads, vocal data, traces and preferences. It does not establish cross-platform comparability.

The app checks the bounded source and local destination again before applying the reviewed copy. A protected atomic replacement retains the prior imported file through readback. If verification fails and rollback cannot be confirmed, reopen the app and inspect history before retrying. Keep the original backup. No external file is modified during import.

For synthetic acceptance, cancel both pickers, confirm an import, relaunch, and retry the identical file. Expect one score and zero additions on retry. Check mixed conflicts, changed sources, linked files, account collisions and failed readback with AppleBackupFileTests. Use a separate disposable destination for physical Files acceptance.
