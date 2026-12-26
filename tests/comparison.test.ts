import { expect, test } from "bun:test";
import { prepareTones } from "../src/audio/toneSchedule";
import {
  answer,
  block,
  demo,
  differences,
  ended,
  key,
  order,
  playMore,
  results,
  start,
  type Difference,
} from "../src/domain/training/comparison";

function seeded(seed: number) {
  return () => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed;
  };
}

for (const mode of ["practice", "assessment"] as const) {
  const n = mode === "practice" ? 12 : 24;
  test(`${mode} preserves both absolute gain marginals and every order cell per sign`, () => {
    for (const d of differences) {
      for (const random of [seeded(d), () => 0, seeded(42)]) {
        const pairs = block(d, mode, random);
        expect(pairs.length).toBe(n);
        for (const sign of [0, 1]) {
          const set = pairs.filter((p) => key(d, p) === sign);
          expect(set.length).toBe(n / 2);
          for (const cell of ["equal", "rise", "fall"])
            expect(set.filter((p) => order(p) === cell)).toHaveLength(n / 6);
          for (const position of [0, 1])
            expect(set.filter((p) => p[position].peakGain === 0.08)).toHaveLength(n / 4);
          for (const peak of [0.08, 0.16])
            expect(set.filter((p) => p.every((t) => t.peakGain === peak))).toHaveLength(n / 12);
        }
        for (let mask = 0; mask < 8; mask++) {
          expect(
            pairs.filter(
              (p) => key(d, p) === ((mask >> ["equal", "rise", "fall"].indexOf(order(p))) & 1),
            ),
          ).toHaveLength(n / 2);
        }
        for (const p of pairs) {
          const [a, b] = prepareTones(p, 35).scheduleAt(1, 48000);
          expect(b.at - a.end).toBeCloseTo(0.2, 12);
          expect(Math.abs(1200 * Math.log2(b.frequencyHz / a.frequencyHz))).toBeCloseTo(d, 9);
          for (const tone of [a, b]) {
            expect(tone.end - tone.at).toBeCloseTo(0.4, 12);
            expect(tone.attackEnd - tone.at).toBeCloseTo(0.012, 12);
            expect(tone.end - tone.releaseStart).toBeCloseTo(0.025, 12);
            expect(tone.frequencyHz).toBeWithin(110, 880.000001);
          }
        }
      }
    }
  });
  test(`${mode} A4 order is balanced at both volume limits`, () => {
    const pairs = block("gain", mode, seeded(23));
    expect(pairs.length).toBe(n);
    expect(pairs.filter((p) => key("gain", p) === 1)).toHaveLength(n / 2);
    for (const p of pairs) {
      for (const volume of [1, 100]) {
        const [a, b] = prepareTones(p, volume).scheduleAt(0, 48000);
        expect([a.frequencyHz, b.frequencyHz]).toEqual([440, 440]);
        expect([a.peak, b.peak].sort()).toEqual([(0.08 * volume) / 100, (0.16 * volume) / 100]);
        expect(key("gain", p)).toBe(a.peak > b.peak ? 0 : 1);
      }
    }
  });
  test(`${mode} counts only complete responses and derives condition splits`, () => {
    for (const task of [400, "gain"] as const) {
      let r = start(task, mode, 25, seeded(1));
      for (let i = 0; i < n; i++) {
        expect(results(r)).toBeNull();
        if (i) r = playMore(r);
        expect(() => answer(r, 1, 10)).toThrow();
        r = ended(r, 2000 * i + 1100);
        expect(() => ended(r, 2000 * i + 1200)).toThrow();
        if (mode === "assessment") expect(() => playMore(r)).toThrow();
        expect(() => answer(r, 0, 2000 * i)).toThrow();
        r = answer(r, key(task, r.pairs[i]), 2000 * i + 1300);
        expect(() => answer(r, 1, 2000 * i + 1400)).toThrow();
        expect(r.answers[i].ms).toBe(200);
      }
      const report = results(r);
      expect(report?.total).toMatchObject({ n, correct: n, interval: { high: 1 } });
      expect(report?.byAnswer.map((s) => s.correct)).toEqual([n / 2, n / 2]);
      if (task === "gain") expect(report?.pitch).toBeNull();
      else {
        expect(report?.pitch?.aligned.map((s) => s.n)).toEqual([n / 3, n / 3]);
        expect(report?.pitch?.unequal.n).toBe((2 * n) / 3);
        expect(report?.pitch?.cells.flatMap((cell) => cell.byAnswer.map((s) => s.n))).toEqual(
          Array(6).fill(n / 6),
        );
      }
      expect(() => playMore(r)).toThrow();
    }
  });
}

test("lower endpoint and last uint32 draw use symmetric support, excluding demo levels", () => {
  for (const d of differences) {
    for (const x of [0, 2 ** 31, 2 ** 32 - 1]) {
      let i = 0;
      for (const p of block(d, "practice", () => (i++ < 12 ? x : 0))) {
        const [l, h] = p.map((t) => t.frequencyHz).sort((a, b) => a - b);
        expect(l).toBeCloseTo(110 * (8 / 2 ** (d / 1200)) ** (x / 2 ** 32), 11);
        expect(h).toBeLessThanOrEqual(880);
      }
    }
    expect(0.5 + d / (2 * (3600 - d))).toBeLessThanOrEqual(0.5625);
  }
  for (const d of [700, 1200] as const) {
    expect(() => block(d as Difference, "practice", seeded(1))).toThrow();
    expect(demo(d)[1].frequencyHz).toBe(220 * 2 ** (d / 1200));
  }
});

test("rejects invalid draws, retries the modulo tail and fails closed on exhaustion", () => {
  for (const x of [-1, NaN, Infinity, 0.2, 2 ** 32, 2 ** 32 - 1])
    expect(() => block("gain", "practice", () => x)).toThrow();
  let i = 0;
  expect(block("gain", "practice", () => (i++ === 0 ? 2 ** 32 - 1 : 0))).toEqual(
    block("gain", "practice", () => 0),
  );
  expect(i).toBe(12);
  expect(block(100, "assessment", seeded(17))).toEqual(block(100, "assessment", seeded(17)));
});

test("32 replays share the exact immutable pair and reset response timing", () => {
  let r = start(25, "practice", 35, seeded(42));
  const first = r.pairs[0];
  expect(Object.isFrozen(first) && first.every(Object.isFrozen)).toBe(true);
  for (let i = 0; i < 32; i++) {
    r = playMore(ended(r, i * 2000));
    expect(r.pairs[0]).toBe(first);
  }
  r = ended(r, 64000);
  expect(() => playMore(r)).toThrow();
  expect(answer(r, 1, 64123).answers).toEqual([{ number: 1, choice: 1, ms: 123, replays: 32 }]);
});
