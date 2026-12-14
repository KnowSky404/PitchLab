# Browser and audio validation

Use Bun 1.4.4 and Node 24. Install the locked dependencies with `bun install --frozen-lockfile`. Run `bun run check`, then `bun x playwright install --with-deps chromium firefox webkit` and `bun run test:e2e`. On Linux, Firefox needs an output device. Start PulseAudio (e.g. `pulseaudio --start --exit-idle-time=-1`) on a headless runner. A virtual sink suffices. Playwright builds the app and starts Wrangler locally on 127.0.0.1:4173. Keep that port free.

The suite exercises Web Audio scheduling and completion events, real browser IndexedDB, navigation and reload, a mobile viewport, both session lengths, assessment concealment, filters, settings, export and deletion. Fault injection covers blocked storage and unavailable audio. The explorer test observes oscillator frequencies without replacing playback. Bun tests use injected clocks, deterministic random draws and fake-indexeddb.

Mocked provider tests exercise first upload, repeat upload and download after reload without entering a file name or ID. Check that duplicate secret Gists require selection. For live verification on a separate device, follow [Manual sync](SYNC.md) using disposable data.

## Manual release checklist

Run the following on each row below. Record browser/OS version, output route, pass/fail and reproduction steps without device identifiers or learner data. Use a disposable browser profile for deletion tests.

1. Load each route directly over HTTPS, refresh, and use back/forward. Try portrait, landscape, zoom, light/dark system changes and keyboard-only navigation. Inspect focus, contrast and touch targets.
2. Start at low volume. Check that no audio starts before interaction. Test A4, adjust the level, tap white and black keys rapidly, use shortcuts and move to A5. Verify pitch doubling, silence on stop/navigation and no clicks or overlap. Compare speaker and headphone output.
3. Complete ten practice trials. Check replay identity, signed feedback, no answers during playback and one score per answer. Start another group and leave, cancel or change volume. Check status and missing counts.
4. Complete a 20-trial assessment. Check two distinct tones, silence in the gap, no answer hints or replay, post-session details and balanced directions. Try a call, lock/unlock, backgrounding and output disconnection. Check cancellation and recovery on the next explicit gesture.
5. Refresh, filter history and verify protocol-specific trends and JSON counts. Exercise single deletion, cancel a clear operation, then confirm it. Check a restricted-storage profile for a visible warning. Check silent mode and audio interruption handling on iOS/iPadOS.

| Physical environment         | Status  |
| ---------------------------- | ------- |
| iPhone Safari                | Pending |
| iPad Safari                  | Pending |
| macOS Safari                 | Pending |
| macOS Chromium and Firefox   | Pending |
| Windows Chromium and Firefox | Pending |

Linux browser automation, including WebKit, cannot establish real-device audibility, latency, loudness, click suppression or Safari compatibility. Do not release on the strength of automated checks alone.
