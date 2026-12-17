# Release policy

PitchLab has independent release lines. Neither a version in source nor a
passing preflight authorizes a tag, signing, deployment or release.

| Unit  | Public contract                                                                                               | Authoritative SemVer                                           | Proposed tag       |
| ----- | ------------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------- | ------------------ |
| Web   | Training routes and published exercise, export and sync behavior; preserve documented IndexedDB compatibility | Root `package.json` version                                    | `web-v<version>`   |
| Apple | iPhone/iPad training, history and documented import/sync compatibility                                        | Xcode `MARKETING_VERSION` resolved for the PitchLab app target | `apple-v<version>` |

The Apple marketing version is a numeric triplet. Xcode
`CURRENT_PROJECT_VERSION` is a separate positive platform build number, not
SemVer, and must increase as required for the chosen distribution channel.
TestFlight or an isolated device PRE can use a build of the intended numeric
marketing version without creating a Git prerelease. PitchLabCore is an internal
package, not a separately versioned release. Data-format and exercise-protocol
versions are separate contracts and do not move automatically.

Compare all changes since the last stable release for that unit. Under the
adopted 0.y.z policy, breaking changes, features and public deprecations bump
MINOR and reset PATCH; compatible fixes alone bump PATCH. Starting at 1.0.0,
breaking changes bump MAJOR (reset lower fields), compatible features and public
deprecations bump MINOR (reset PATCH), and compatible fixes bump PATCH. Commit
prefixes are hints, not acceptance evidence. Document compatibility, migration
and rollback for behavioral and schema changes before release. PRE is candidate
acceptance, not shorthand for a SemVer suffix.

Run locally from the repository root (Python 3.10+; Apple source checks use
macOS `plutil`):

```sh
python3 -B scripts/test_check_release.py
python3 -B scripts/check_release.py web
python3 -B scripts/check_release.py apple
```

The version checks run read-only in the existing CI paths. Apple CI also checks
the built simulator app's version and build number. To preflight an authorized
release candidate, first refresh and reconcile Git tags and published history
with the approved upstream; local tags alone cannot prove remote history is
complete. Then pass `--tag` as `web-v<version>` or `apple-v<version>` as
applicable. The checker rejects nonmatching names, duplicates and candidates
that don't increase precedence on the same prefixed release line, including
metadata-only changes. Other lines and historical tags remain unchanged;
manually reconcile any earlier unprefixed releases or conflicting tags before
creating a new candidate. Never rewrite an existing published tag or release.

There is no automated publication, versioned Web archive, or release changelog
to validate today. For Web, record exact source tree, locked inputs, Web build
digest and reviewed release notes for the isolated PRE, then follow
[Deployment](DEPLOYMENT.md); the already-deployed Web Worker is not proof of
Git release/tag history. On Apple pass `--apple-info-plist` with the candidate
app's built plist, record its digest and verify device acceptance and signing
separately. Simulator metadata and tests are not TestFlight/App Store acceptance.
