# Apple and Web feature parity

Scope: iPhone/iPad build 5 compared to the Web source on its baseline and the public [PitchLab site](https://pitchlab.knowsky404.com/). The deployed HTML served `index-WxVhXGAr.js` and `index-Cdvhcat_.css` during this audit. This inventory is source-verified, not physical-device, signed CloudKit, or live-provider acceptance.

| Area | Web | Apple | Next acceptance or prerequisite |
| --- | --- | --- | --- |
| Reference Tone Explorer | C2–B6, piano layout and letter shortcuts; pitch, frequency, solfège, MIDI, audio stop | Partial. C2–B6 note grid, core readouts and stop; iPad Explorer-scoped letter shortcuts | Select the Explorer’s keyboard control first; validate physical iPad keyboard focus and output separately. Piano layout remains Web-only. |
| Pitch Direction | Practice and assessment, playback/replay rules, summaries, filtering, detailed trial history | Partial. Two native modes and completed summaries; transient completed-practice review and 50 recent offline device-local trial details; no full history analytics | Keep local practice evidence separate from exported and account-scoped summaries; retain assessment rules and scoring |
| Offline history reporting | Full and subset exports, CSV/JSON/Markdown, completed-session analysis | Partial. Native supports mode, interval and completion-date filters and CSV/Markdown of matching completed device summaries; not a Web backup or restore | Design cross-platform reporting explicitly; show different evidence levels, never fabricate trials |
| Manual Gist/WebDAV | Browser backups and the separate Pitch Direction exchange format | Partial. Native backup and separate compatible Pitch Direction exchange; device and Web sources are labeled | Confirm existing formats with synthetic provider cases before live accounts; keep the Apple-only backup and Web backup formats distinct |
| Pitch and vocal work | Microphone opt-in; pitch monitor, voluntary pitch control, matching and associated analysis | Missing. Native exposure is playback only | Native signal/state/privacy spec first, then synthetic numerical validation, explicit device-test consent, tracking across interruptions and input routes |
| Local preferences and UI | Language, level, appearance, solfège preferences | Partial. Language and level, device-local system/light/dark appearance and optional solfège labels; iPhone bottom and iPad adaptive tabs | Preserve native navigation and document opt-in preferences, don't conflate playback gain and perceived volume |
| Private iCloud | Not offered | Native-only opt-in developer builds; distribution candidate has no iCloud entitlement | Re-validate on two consenting physical devices with isolated accounts and proper signing before claiming support |

The dependency-ordered [implementation and acceptance ledger](PARITY_MILESTONES.md) tracks the remaining gaps.

## Offline report vs backup

**History → Export training CSV/Markdown** asks the user to choose an output location with the system Files interface. The app itself does not contact a sync provider or modify history. It exports completed native records available to the device manual-history view, including native summaries previously imported into that view. It excludes the separately stored Web-exchange archive and private iCloud-scoped history. Storage validation conflicts stop the export; the UI never silently falls back to a partial snapshot.

The UTF-8 CSV uses CRLF, newest-first rows and these typed fields: `completed_at_utc` (ISO 8601 UTC with milliseconds), `mode` (`practice` or `assessment`), `difference_cents`, `correct`, and `total`. The Markdown contains the same typed values as a readable table in UTC. Neither report contains identifiers, credentials, account metadata, recordings or trial data. It is not read by the Web or Apple backup/import flows. Use [the documented exchange](../DIRECTION_EXCHANGE.md) when the goal is interoperability rather than a spreadsheet report.

Native History opens round details without writing. Older, imported and iCloud Apple summaries show completion, mode, interval and score only. Imported, validated Web Pitch Direction sessions also show each existing answer and its expected result. No trial-level data is synthesized and trends still require comparable stored conditions.

A naturally completed native practice round can show the generated frequency pairs, signed intervals, answers, response times and replay counts on its result screen only. Leaving the screen dismisses that review; reset clears the round. Assessments and partial rounds do not expose individual answers. When iCloud sync is off and not being configured, newly completed device practice can also produce a separate versioned local detail file. Only the 50 newest qualifying practice files stay reviewable, attached to their unchanged device summary. A missing or invalid detail falls back to the summary. Details are not backed up or used in CloudKit, Gist, WebDAV, exchange files, or reports.

Settings → Training history → Clear local practice details removes only this device’s stored practice detail after confirmation. It preserves all scores, iCloud state, and existing exports. New eligible offline rounds can still save details.
