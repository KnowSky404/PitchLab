# Native History and private iCloud validation

## What ships by default

The ordinary app, simulator and CI run locally with no iCloud configuration. Pitch Direction commits one versioned [summary](../MEASUREMENT.md#native-round-lifecycle) when the final answer is accepted. Abandoning practice, interrupting an assessment and using Tone Explorer create no entries. The summary appears immediately, even without network access. Local files use complete protection under Application Support and their directories are excluded from backup. Removing the app can lose local-only history.

A UUID is assigned at round start. Retry uses that ID even when the timestamp or presentation changes. Two independently completed rounds with identical scores and timestamps are separate. Each original round file is an immutable summary. [Manual transfers](MANUAL_SYNC.md) use a separate device-only snapshot for imports and exclude all account files. Foundation provides atomic writes and same-volume moves between device, pending and confirmed directories. This small append-only dataset needs no database migration, implicit mirroring or shared Web storage. A larger history may warrant an indexed store and incremental change tokens.

## Consent and reconciliation

- Only an explicitly CloudKit-enabled device build offers **Settings → Training history → Sync new rounds with iCloud**. It starts off. Turning it on checks the current private account and saves the opt-in only after the first reconciliation succeeds. A failed or interrupted first check leaves the switch off; retry explicitly. Rounds completed while that first check is underway stay device-only. Successful prior opt-in is not cleared by a transient refresh failure. A local SHA-256 digest of the container-scoped CloudKit user record name binds consent and partitions files. The raw account identifier is never saved, logged or added to a payload. The digest stays outside the training data.
- Every completed round lands on the device first. With consent and an active verified account, a fresh identity check can move that specific file to its pending directory. A missing identity, cancellation before verification, app termination during the check or a different account leaves it device-only. No later iCloud scan uploads device-only scores, including those from before opt-in. Device-local rows are visible to anyone who can open the app on this device.
- Account verification does not guarantee network reachability. A verified pending file survives an upload failure and app restart. Open History, return to the foreground, complete another eligible round or use **Check iCloud now** to retry. There is no background promise. The success label describes a completed check only. Check each device again to observe eventual convergence.
- On backgrounding, an account-change notification or identity failure, discard in-memory account rows and cancel stale operations. A different account cannot reuse the binding. Switch back to the original account or explicitly disable and enable for a new one. Turning sync off hides account history and stops new requests. Local caches and private server data remain. A submitted request may already have reached the server.
- Only pending UUIDs can be uploaded. A successful upload or identical server copy moves the file to the confirmed cache. Imported and previously confirmed rows are never uploaded from cache. This milestone has no delete propagation. Removing a server row does not purge existing local caches. Invalid data or conflicting contents for a UUID block reconciliation without overwriting either copy.
- The adapter pages through the private custom zone `PitchLabHistoryV1` from the beginning. Each `HistoryEntry` record uses the UUID as its name and one Bytes field `payload`. Each child requires an existing randomly named `HistoryAnchor` parent in the same zone. The anchor has one Int64 field, `schemaVersion`, set to 1; Development can also read legacy empty anchors without rewriting them, while Production requires the version marker. Never copy an anchor to another account. Requests verify identity before and after I/O. Inserts use optimistic conflict checks in batches of up to 100. There are no public, shared or Web records.

## Developer-only setup

Use a disposable local project copy and an authorized Apple development team with an existing development container. Do not change the shared project, production schema or signing credentials for this test. If the team lacks a provisioned container or profile, stop before signing and obtain separate owner approval.

1. In the local copy select the PitchLab app target, the authorized team and a matching development provisioning profile. Verify the app identifier and that the profile permits iCloud and CloudKit.
2. Under Signing & Capabilities select iCloud, CloudKit and the authorized container as the sole default container. Verify the signed entitlements for CloudKit, its container identifiers and the Development environment. No push delivery or background fetch is used. Keep entitlements and personal settings out of Git.
3. For the app target's Debug configuration only, append `PITCHLAB_CLOUDKIT` to Active Compilation Conditions while retaining `DEBUG` and inherited flags. Install on both development devices. Never enable this flag on a device lacking the entitlement. The adapter uses the default container only after consent.
4. Check the signed app and the embedded provisioning profile together. From the repository root, run this local, read-only check; do not paste profile contents or identifiers into a report:

   ```sh
   python3 apps/apple/scripts/check_cloudkit_signing.py /path/to/PitchLab.app "$PITCHLAB_DEVELOPMENT_CONTAINER"
   ```

   Set the variable locally to the authorized container. A plain beta or wildcard provisioning profile must fail. A pass checks signing metadata only: check the build condition and that each intended device is already authorized separately; it does not contact iCloud. If decoding fails under a tool sandbox, run it in the local Mac Terminal rather than bypassing the check.
5. Verify both devices point to the same Development database. First writes can create development record types. Never promote a schema, archive or distribute this validation build.

For an unsigned compile check of the opt-in branch, run from the repository root

```sh
xcodebuild -project apps/apple/PitchLab.xcodeproj -scheme PitchLab \
  -derivedDataPath .task/history/Unsigned -destination 'generic/platform=iOS' \
  -configuration Debug CODE_SIGNING_ALLOWED=NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=DEBUG PITCHLAB_CLOUDKIT' build-for-testing
```

The [normal simulator tests](DEVELOPMENT.md#command-line) use isolated temporary directories and an injected in-memory transport for deterministic fault tests. Neither check signs in to iCloud, provisions resources or proves that Apple servers accept the schema.

## Read a failed check without exposing user data

In a CloudKit validation build, the status may include a short support code. Report only that code, OS version and whether the switch stayed on. It is not an account identifier or a server message. A code before the dash is the stage; the optional number after the dash is an Apple CloudKit error code.

| Stage   | Operation                              |
| ------- | -------------------------------------- |
| A1      | Check iCloud account availability      |
| A2      | Verify the private account identity    |
| Z1 / Z2 | Read / create the private zone         |
| H1 / H2 | Read paged history / check the anchor  |
| W1      | Save the anchor or new history entries |

Account failures still hide private rows and cancel stale operations. A temporary operation failure preserves the verified archive and can be retried. A code does not prove a missing schema or an account sign-out by itself. Do not submit screenshots that show training data or use guides that require switching the user's personal iCloud account.

## Signed two-device acceptance

Use only authorized test devices, dedicated test accounts and synthetic Direction rounds. Never change an owner's personal iCloud account. Record the exact build and environment. Run Development acceptance first. Repeat on the actual internal TestFlight build only after separate authorization for Production testing. Do not mix environments or infer a pass from earlier builds.

1. With sync off, finish a practice on the phone. Relaunch and verify one row. Enable sync on both devices with the same test account. Confirm the original device-only row stays off the tablet.
2. Complete a 700-cent practice on the phone and a 1200-cent assessment on the tablet. Interrupt a second assessment. Refresh both devices until both new completed scores appear once with matching dates and counts. Compare after repeated refreshes and restarts.
3. Verify the two expected payloads and parent references in the authorized test environment. Confirm that only completed Direction summaries are transferred. Exclude trial details, signal volume and gain, vocal summaries, recordings, settings, Web data and account identifiers. Mark any unavailable server-side inspection pending.
4. Interrupt connectivity during a verified upload, restart and reconnect. Confirm eventual delivery once. Separately test an unavailable account during completion. Verify the device-only score is never subsequently uploaded.
5. With specific permission on an isolated test device, disable sync during a read and switch to a second test account. Confirm that the first account's cache is hidden, its queue stays isolated and no first-account entries appear in the second private database. Device-only scores remain local and can still be visible. Reconnect the original account to confirm recovery.
6. Record OS, outcome and error category alongside the build and environment. Keep account names, identifiers and actual training files out of reports. Preserve local data when leaving the test build. Switching builds cannot reverse server writes.

Apple references include [capability setup](https://developer.apple.com/documentation/cloudkit/enabling-cloudkit-in-your-app), [account availability](https://developer.apple.com/documentation/cloudkit/ckcontainer/accountstatus(completionhandler:)), [account notifications](https://developer.apple.com/documentation/foundation/nsnotification/name-swift.struct/ckaccountchanged), [private custom zones](https://developer.apple.com/documentation/cloudkit/ckrecordzone), [paged changes](https://developer.apple.com/documentation/cloudkit/ckdatabase/recordzonechanges(inzonewith:since:desiredkeys:resultslimit:)) and [parent requirements](https://developer.apple.com/documentation/cloudkit/ckrecord/parent).

## Internal TestFlight candidate

**Pending for the next build.** Follow the [internal acceptance checklist](BETA.md). Build 12 cannot be reused. Standard Release stays offline by default and excludes the CloudKit adapter. The [device build conditions](../../apps/apple/PitchLab/History/HistoryStore.swift) distinguish Debug with `PITCHLAB_CLOUDKIT` (Development) from non-Debug Release with `PITCHLAB_CLOUDKIT_TESTFLIGHT` (Production). Simulators use neither adapter.

1. Only for an authorized iCloud candidate, add `PITCHLAB_CLOUDKIT_TESTFLIGHT` to the local Release compilation conditions. Preserve inherited settings and exclude `DEBUG` and the Development flag. Use the matching App Store distribution profile and a local entitlements file with the sole approved CloudKit container, CloudKit service and Production environment. Keep signing inputs out of Git.
2. Verify the exact container's Production schema before upload. Require `HistoryAnchor` with Int64 `schemaVersion` and `HistoryEntry` with Bytes `payload`. Review parent references and rule out unrelated schema, index or security-role changes. Stop on missing or unverified requirements. Schema promotion requires separate approval.
3. Export for App Store Connect internal testing only. Check the final exported app locally using the approved container value. Never include the profile, container value or signing output in shared evidence.

   ```sh
   python3 apps/apple/scripts/check_cloudkit_signing.py --internal-testflight \
     /path/to/PitchLab.app "$PITCHLAB_PRODUCTION_CONTAINER"
   ```

4. A pass checks signing metadata only. Independently confirm the Production adapter, absence of Debug fixtures, and the [microphone purpose](../../apps/apple/Info.plist) with [English and Simplified Chinese localizations](../../apps/apple/PitchLab/Resources/InfoPlist.xcstrings). Foreground Monitor, Control and Matching require explicit Start. Both offline and iCloud candidates must pass the same hardware and privacy checks. CloudKit consent never grants microphone permission.
5. After approved internal delivery, verify the [two-device procedure](#signed-two-device-acceptance) on the processed build. Signing checks, Development results and simulated reconciliation cannot establish Production behavior. Hold expansion on missing evidence, failed synchronization or account isolation defects.

A fresh Production install starts opted out. Development consent and account queues or caches do not transfer to Production. An upgrade can retain prior Production consent. Verify the current identity before showing private history. Pre-consent device rounds stay local. Only newly completed eligible Direction rounds enter the upload queue. Disabling sync hides account rows and leaves private server data and local caches in place. No external distribution, schema change or account modification is authorized here.
