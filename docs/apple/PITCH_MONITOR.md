# Native Pitch Monitor foundation

Status: **offline analysis only**. The app still does not request microphone access.
There is no native Monitor screen, capture, trace, anchor persistence or export in
this slice. The existing playback, direction scores, history and sync are unchanged.

## Native measurement contract

[PitchLabCore](../../apps/apple/Packages/PitchLabCore) accepts one complete mono
Float32 PCM frame per call. The reusable Swift detector aligns with the fixed
default [Web YIN v1](../../src/audio/yin.ts) profile, not its configurable analysis
ranges. The current native admission range is 16–96 kHz; reject unsupported formats
without allocation or an implicit sample-rate conversion.

- Analysis frame: 64 ms; recommended hop: 40 ms; each independently rounded to
  native-rate samples. Future capture code owns frame assembly and frame-end
  timestamps. No timeline or smoothing is implemented here.
- Valid estimates use 60–1050 Hz, RMS at least 0.003, peak below 0.999 and YIN
  confidence at least 0.87. The detector averages PCM into shorter scratch
  vectors before computing the normalized difference, then refines the period
  and checks fractional residuals at the original sample rate to avoid an
  artificial lower-octave estimate.
- Wrong-size frames throw an input error; silence, clipping, non-finite values,
  low quality and out-of-band readings yield no pitch and zero confidence.
  In addition to Web's full decimation buckets, native validates the possible
  trailing partial bucket for non-finite values and clipping because it can be
  used during interpolation. RMS is not a calibrated loudness measure.
- Scratch buffers are reused. The eventual capture owner must serialize analysis,
  manage frame backpressure away from the real-time callback, and reset the
  stream on format changes or gaps. No analysis output is persisted by this API.

## Verification and next slice

Host Swift tests mirror default Web synthetic sine, harmonic, octave and phase
benchmarks and add explicit native malformed-input and buffer-reuse checks. The
10-cent clean-frame and 30-cent moving-frame limits apply only to the stated
synthetic fixtures; passing does not establish microphone accuracy, calibrated
latency, streaming throughput or hardware acceptance.

The next integration needs an explicitly initiated, foreground-only capture
session, normal OS permission handling, actual route sample-rate and interruption
handling, immediate stop on user action or leaving Monitor, and visual no-signal
states distinct from zero error. Use synthetic frames for automated tests and a
separately authorized physical-device run for audible/voice behavior. Keep raw
PCM ephemeral and out of records, logs, exports and cloud sync. See the
[measurement protocol](../MEASUREMENT.md) before adding trace/anchor parity or
scored vocal exercises.

## Offline capture-session boundary

`PitchCaptureSession` implements the next layer as a pure, adapter-driven
contract. It starts idle and not foreground until the containing scene says
otherwise. Each explicit start returns a fresh token. Complete permission for
that token, confirm the active route sample rate once, then feed contiguous
mono frames on one serial analysis owner. A denial, stop, backgrounding,
format/route change, dropped chunk or interruption prevents implicit resume
and invalidates old PCM delivery. Stale permission completions or callbacks
cannot reactivate a session.

The ring stores only one analysis window. Input chunks are limited to 4,096
samples per call; an oversized chunk interrupts instead of silently stitching
data across a gap. Split larger contiguous callbacks before dispatch if the
adapter can guarantee order and bounded buffering. The boundary reports frame
end based on the cumulative accepted sample count (round to whole milliseconds
when constructing Web-compatible measurements), not callback arrival time.
The host tests exercise fake callbacks and input windows; they do not replace
verification that the eventual adapter removes audio taps, stops the engine
and drops queued PCM on all termination paths. No hardware adapter or UI is
connected yet.

## Adapter event contract and approval gate

**Current milestone remains playback-only.** No record usage description,
production capture source or Monitor navigation is present. `PitchMonitor`
defines the data-only boundary and is exercised by an offline fake source. It
presents estimated Hz, nearest note and signed deviation, optional independent
target deviation, and a trace of at most five seconds and 128 points. Unvoiced
points are gaps. The anchor candidate follows the Web rule: at least 14 voiced
points among the last 15, at most 45 cents across them, the eighth sorted voiced
value within 65–1000 Hz, rounded to 0.01 Hz. It is not saved or classified.

For the approved future capture milestone:

| Event                                                                           | Adapter responsibility                                                                                                                                                                                                                        |
| ------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Explicit Start on visible foreground Monitor                                    | Dispatch the returned permission command through the system API. Never request in a view initializer or on launch. Describe foreground, device-only analysis and no recording.                                                                |
| Permission granted for the current token                                        | Use the returned start command to establish the actual input format and activate exactly one foreground session. Keep the mic off during playback-only use; never route microphone audio to output.                                           |
| PCM callback                                                                    | Copy only bounded chunks to a serial analysis owner; never call analysis, block waiting, or access views on the real-time audio callback. If any chunk is lost, invalidate the current source rather than bridge the gap.                     |
| Stop, leaving Monitor, scene becoming inactive, interruption, route/format loss | Cancel pending start, remove the tap, stop engine, deactivate the owned session, and drop queued samples for that token. A source receiving Stop before an asynchronously dispatched Start must never activate. Do not auto-restart.          |
| High-level rendering                                                            | Present separate idle/request/denied/interrupted/no-signal states with accessible text, not just color. Publish only bounded value snapshots, never raw PCM. Keep capture outside scoring, history, exports and sync.                         |
| Validation                                                                      | Use a fake source to cover reducer commands and UI state before a separately authorized physical mic test. Verify permission failure, route loss, background and audio interruption stop the actual engine; measure input latency separately. |

Any future scalar anchor persistence must be local, explicit, reversible, and
separate from PCM disclosure or sync. Do not turn it on by adding this foundation.

## Vocal Control v1 measurement foundation

The native core can evaluate an already bounded foreground response trace
against the Web Vocal Control v1 rules, with no input source or UI connection.
It preserves voiced-time weighting, null gaps, endpoint and midpoint
prerequisites, consistency thresholds and unmeasurable results. This is a
synthetic-only numerical checkpoint, not a device exercise. The existing
[Web measurement contract](../MEASUREMENT.md#vocal-control) is unchanged.

## Vocal Matching v1 measurement foundation

The native core also scores synthetic, completed Vocal Matching v1 response
windows, including in-tune weight, stable hold boundaries, error/correction
statistics and insufficient coverage. It excludes Web legacy import-only
rounding behavior. No audible reference, target draw, replay, microphone,
session persistence or assessment-feedback policy is added. See the
[shared fixtures](../../shared/test-vectors/README.md#vocal-matching-v1).

## Synthetic PCM-to-score integration

The offline Core test harness drives actual window assembly and pitch detection
with generated 16 kHz mono samples, then evaluates the completed five-second
response. It checks frame-end rounding, timeout exclusion, audible-input-free
generated tones, glide direction, broken holds and silence. The 64 ms leading
window is not counted as voiced response time. The test-only synthetic driver
does not invoke OS authorization, use an audio route or play a reference.
Exercise timing on physical input, clock anchoring to real playback, I/O
ownership and route cleanup still require dedicated device acceptance.
