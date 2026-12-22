# Music reference vectors

[Music v1](music-v1.json) describes numerical behavior for twelve-tone equal temperament at A4 = 440 Hz. The version applies to this fixture independently of [training protocol versions](../../docs/MEASUREMENT.md). Both suites read the same file from a checkout. From the repository root run

```sh
bun test tests/music-vectors.test.ts
swift test --package-path apps/apple/Packages/PitchLabCore
```

- `notes` checks MIDI 0–127 spellings, fixed do, octave, pitch class and frequency. MIDI 0 is C-1. C starts each octave.
- `nearest` checks continuous MIDI, conversion back to Hz and signed error from the closest note. Round the computed continuous MIDI to the nearest integer with exact ties towards positive infinity, then validate the note. MIDI −0.5 selects 0 (JavaScript can return −0). The samples at 69.49999 and 69.50001 bracket a tie by 0.001 cents.
- `intervals` checks signed cents relative to an explicit target and transposition from that target. Positive means sharp. Keep octave differences. The Swift absolute error must equal the magnitude of the signed reference.
- `invalidHz` also applies to tuning. `invalidNoteMidi` applies to discrete notes only. `outsideNearestHz` gives valid frequencies whose closest note falls outside 0–127. Each suite adds NaN and infinities locally because JSON cannot represent them.

## Reference derivation

Expected values are independent of both production libraries. Using Python Decimal with 55 significant digits, evaluate `440 × 2^((m − 69)/12)` for the stated decimal MIDI and `440 × 2^(c/1200)` for the specified cents. Round once to binary64 for JSON. Compute nearest error as `100 × (m − nearestMidi)` in decimal. The 660 Hz and 440 Hz pair uses `±1200 × ln(1.5)/ln(2)` and distinguishes a 3:2 ratio from a 700-cent interval.

Allow absolute differences up to 1e-9 Hz, 1e-10 MIDI and 1e-8 cents for binary64 arithmetic and math library variation. Names, labels and integer fields must match exactly. These tolerances apply only to numerical tests. They do not define scoring thresholds or establish device audibility, tuning accuracy, gain, loudness or latency.

At extreme positive finite values outside the vectors, dividing two frequencies can overflow or underflow. Web can then return infinite MIDI or cents. Swift falls back to subtracting logarithms for those ratios to retain a finite result. Web behavior is unchanged.

## Pitch Direction exchange v1

The [wire fixture](direction-exchange-v1.txt) contains one synthetic Apple practice score and one complete synthetic Web practice session with a replay. The text extension preserves compact JSON bytes across formatters. See the [contract and verification steps](../../docs/DIRECTION_EXCHANGE.md).

## Vocal Control v1

The vocal-control-v1.json fixture is generated solely from synthetic, piecewise
constant cent offsets relative to 220 Hz. Expand each case on its given hop,
remove the listed observation indices, and supply nil for unvoiced bins.
Expected fields are pinned outputs of the existing Web v1 calculation, not an
independent measurement or a recording. Both the Swift and Bun tests compare
every result field. Exact values are required for outcomes, flags and frame
counts; the absolute tolerance covers math-library differences only.

Cases cover all five motions, wrong direction, inverse movement, insufficient
coverage, missing midpoint or adjacent pairs, timestamp gaps, both adjacent
sides of the 80-cent rule, and silence. Swift also rejects malformed/out-of-order
input before evaluation. No capture, target selection, session scoring or
persistence is validated by these vectors.

```sh
bun test tests/vocal-control-vectors.test.ts
swift test --package-path apps/apple/Packages/PitchLabCore
```

## Vocal Matching v1

The vocal-matching-v1.json vectors expand each run into numeric offsets from
its target, preserving null and omitted observations. Compare every result
field to the pinned outputs of the current inclusive Web v1 scorer. Cases
cover 40% coverage, tolerance edges, 45-cent spread boundaries, the exact
requested hold, lack of continuity across nulls or skipped timestamps,
+/- corrections and late drift after a hold. Swift additionally rejects
invalid targets and accepts the protocol's inclusive 65–1000 Hz bounds.
These fixtures contain no recorded audio or operating-system capture details.

```sh
bun test tests/vocal-control-vectors.test.ts tests/vocal-matching-vectors.test.ts
swift test --package-path apps/apple/Packages/PitchLabCore
```
