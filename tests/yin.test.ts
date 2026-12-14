import { test, expect } from "bun:test";
import { createDetector } from "../src/audio/yin";
import { cents } from "../src/domain/music";
test("64 ms YIN windows: sine, voiced harmonics, dominant second, sweep and vibrato", () => {
  const errors: number[] = [],
    costs: number[] = [];
  for (const rate of [16000, 44100, 48000, 96000]) {
    const analyze = createDetector(rate);
    const frame = (fn: (t: number) => number) =>
      Float32Array.from({ length: Math.round(rate * 0.064) }, (_, i) => fn(i / rate - 0.032));
    for (const f of [65, 70, 98, 147, 220, 330, 440, 660, 880, 999, 1000]) {
      for (const wave of [
        (t: number) => 0.4 * Math.sin(t),
        (t: number) =>
          0.3 * Math.sin(t) +
          0.25 * Math.sin(2 * t) +
          0.18 * Math.sin(3 * t) +
          0.1 * Math.sin(5 * t),
        (t: number) => 0.1 * Math.sin(t) + 0.6 * Math.sin(2 * t),
        (t: number) => 0.3 * Math.sin(t * 1.0001),
      ]) {
        const buffer = frame((t) => wave(2 * Math.PI * f * t));
        const start = performance.now();
        const result = analyze(buffer, 0);
        costs.push(performance.now() - start);
        expect(result.voiced).toBe(true);
        errors.push(Math.abs(cents(result.hz ?? 0, f)));
      }
    }
    let seed = 234;
    for (const noise of [
      () => 0,
      (t: number) => 0.001 * Math.sin(t * 1382),
      () => {
        seed = (seed * 16807) % 2147483647;
        return seed / 2147483647 - 0.5;
      },
      () => 1,
    ]) {
      expect(analyze(frame(noise), 10).hz).toBeNull();
    }
    for (const phase of [
      (t: number) => 220 * t + 60 * t * t,
      (t: number) => 220 * t + 0.15 * Math.cos(32 * t),
    ]) {
      const sweep = analyze(
        frame((t) => 0.4 * Math.sin(2 * Math.PI * phase(t))),
        20,
      );
      expect(Math.abs(cents(sweep.hz ?? 0, 220))).toBeLessThan(30);
    }
    expect(
      analyze(
        frame((t) => 0.5 * Math.sin(t * 2 * Math.PI * 440)),
        40,
      ).hz,
    ).toBeCloseTo(440, 0);
  }
  costs.sort((a, b) => a - b);
  console.log(
    "YIN",
    errors.length,
    "max cents",
    Math.max(...errors),
    "mean",
    errors.reduce((a, b) => a + b) / errors.length,
    "p95 ms",
    costs[Math.floor(costs.length * 0.95)],
  );
  expect(Math.max(...errors)).toBeLessThan(10);
});

test("reject out-of-range tones instead of scoring a lower octave", () => {
  for (const f of [1100, 1400, 1600]) {
    const input = Float32Array.from(
      { length: 3072 },
      (_, i) => 0.5 * Math.sin((2 * Math.PI * f * i) / 48000),
    );
    expect(createDetector(48000)(input, 0).hz).toBeNull();
  }
});

import { midiToHz } from "../src/domain/music";
test("fractional lag validation separates weak fundamentals from pure second harmonics", () => {
  let max = 0,
    measured = 0,
    rejected = 0;
  for (const rate of [44100, 48000]) {
    const analyze = createDetector(rate);
    for (let midi = 36; midi <= 83; midi++) {
      const fundamental = midiToHz(midi);
      for (const phase of [0, 1, 2])
        for (const amplitude of [1, 0.2, 0.05, 0]) {
          const input = Float32Array.from({ length: Math.round(rate * 0.064) }, (_, i) => {
            const angle = (2 * Math.PI * fundamental * i) / rate;
            return 0.4 * (amplitude * Math.sin(angle + phase) + Math.sin(2 * angle));
          });
          const { hz } = analyze(input, 0);
          const actual = amplitude ? fundamental : fundamental * 2;
          if (actual > 1050) {
            expect(hz).toBeNull();
            rejected++;
            continue;
          }
          expect(hz).not.toBeNull();
          max = Math.max(max, Math.abs(cents(hz ?? 0, actual)));
          measured++;
        }
    }
  }
  console.log("Octave sweep", { measured, rejected, max });
  expect(max).toBeLessThan(10);
});
