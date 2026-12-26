import { expect, test } from "bun:test";
import { prepareTones } from "../src/audio/toneSchedule";
import {
  advance,
  initial,
  stimulus,
  suggestion,
  truth,
  type Practice,
} from "../src/domain/training/adaptive";
import { differences, type Difference } from "../src/domain/training/comparison";
import {
  agree,
  pairs,
  scenarios,
  simulate,
  simulatePractice,
  supported,
  track,
} from "./adaptive-simulation";

function run(answers: string) {
  return [...answers].reduce((before, c) => advance(before, c === "Y"), initial);
}
test("two successive hits narrow, one miss widens and blocked changes reset the streak", () => {
  expect(run("Y")).toMatchObject({ index: 3, streak: true });
  expect(run("YY")).toMatchObject({ index: 2, streak: false });
  expect(run("YNY")).toMatchObject({ index: 4, streak: true });
  expect(run("Y".repeat(8))).toMatchObject({ index: 0, blocks: 1, streak: false });
  expect(run("Y".repeat(12))).toMatchObject({ count: 12, blocks: 3, stop: "boundary" });
  expect(run("NNNNN")).toMatchObject({ index: 5, count: 5, blocks: 3, stop: "boundary" });
  expect(suggestion(run("NNNNN"))).toBeNull();
  expect(suggestion(run(`${"YYN".repeat(5)}Y`))).toBe(100);
});

test("all reachable paths stop by 16, with boundary precedence and no early recommendation", () => {
  let terminal = 0,
    collision = 0;
  function walk(state: Practice) {
    if (state.index < 0 || state.index >= 6 || state.count > 16 || state.blocks > 3)
      throw Error("invalid state");
    if (state.stop) {
      terminal++;
      if (state.count === 16 && state.blocks === 3) collision++;
      if (state.stop !== (state.blocks === 3 ? "boundary" : "limit"))
        throw Error("wrong precedence");
      if (state.stop === "limit" && state.count !== 16) throw Error("early completion");
      if (suggestion(state) !== (state.blocks === 3 ? null : differences[state.index]))
        throw Error("wrong suggestion");
    } else {
      if (suggestion(state) !== null) throw Error("early suggestion");
      walk(advance(state, true));
      walk(advance(state, false));
    }
  }
  walk(initial);
  expect(terminal).toBe(26449);
  expect(collision).toBe(2535);
  expect(() => advance(run("NNNNN"), true)).toThrow();
  expect(() => advance(run(`${"YYN".repeat(5)}Y`), false)).toThrow();
});

test("symmetric draw endpoints, fixed gain, envelopes and gap for both signs at each level", () => {
  for (const d of differences) {
    for (const u of [0, 0.5, 1 - 2 ** -32]) {
      const pair = (sign: number) => {
        let i = 0;
        return stimulus(d, () => (i++ ? u : sign));
      };
      const up = pair(0.5 - 2 ** -32),
        down = pair(0.5);
      expect(truth(up)).toBe("higher");
      expect(truth(down)).toBe("lower");
      expect(up.map((e) => e.frequencyHz)).toEqual(down.map((e) => e.frequencyHz).reverse());
      expect(1200 * Math.log2(up[1].frequencyHz / up[0].frequencyHz)).toBeCloseTo(d, 9);
      expect(up[0].frequencyHz).toBeGreaterThanOrEqual(110);
      expect(up[1].frequencyHz).toBeLessThanOrEqual(880);
      for (const events of [up, down]) {
        const tones = prepareTones(events, 35).scheduleAt(1, 48000);
        expect(tones[1].at - tones[0].end).toBeCloseTo(0.2, 10);
        for (const tone of tones) {
          expect(tone.peak).toBe((0.12 * 35) / 100);
          expect(tone.end - tone.at).toBeCloseTo(0.4, 10);
          expect(tone.attackEnd - tone.at).toBeCloseTo(0.012, 10);
          expect(tone.end - tone.releaseStart).toBeCloseTo(0.025, 10);
        }
      }
    }
  }
  for (const bad of [NaN, Infinity, -1, 1]) {
    expect(() => stimulus(100, () => bad)).toThrow();
    let i = 0;
    expect(() => stimulus(100, () => (i++ ? bad : 0))).toThrow();
  }
  expect(() => stimulus(700 as Difference, () => 0)).toThrow();
});

test("offline reversals use pre-move levels and exclude holds, boundary requests and the 60-trial cap", () => {
  expect(track(8, () => false)).toEqual({ reason: "boundary", i: 9, reversals: [] });
  expect(track(12, () => true)).toEqual({ reason: "boundary", i: 30, reversals: [] });
  const zigzag = track(8, (_, i) => i % 3 !== 0);
  expect(zigzag).toEqual({
    reason: "complete",
    i: 17,
    reversals: [7, 8, 7, 8, 7, 8, 7, 8, 7, 8],
    sum: 45,
  });
  const capped = track(8, (_, i) => i <= 16 || (i > 30 && i <= 58));
  expect(capped).toMatchObject({ reason: "cap", i: 60, reversals: [0, 14, 0] });
  expect(agree(32, 44)).toBe(true);
  expect(agree(44, 31)).toBe(false);
  expect(Array.from({ length: 41 }, (_, i) => i).filter(supported)).toEqual([
    27, 28, 29, 30, 31, 32, 33,
  ]);
});

test("frozen synthetic gates account for every pair and retain disagreement before confirmation", () => {
  const report = scenarios.map(simulate);
  expect(report.map((x) => [x.complete, x.attempted, x.confirmed])).toEqual([
    [54, 42, 2],
    [0, 0, 0],
    [4089, 3121, 1965],
    [3947, 1931, 505],
    [3992, 3299, 2130],
    [4089, 3296, 2076],
    [3840, 2975, 1633],
    [0, 0, 0],
  ]);
  for (const row of report) {
    expect(row.complete + row.boundary + row.cap - row.mixed).toBe(pairs);
    expect(row.attempted + row.discordant).toBe(row.complete);
    if (row.medianAbsolute !== null) {
      expect(row.complete).toBeGreaterThanOrEqual(3277);
      expect(row.medianAbsolute).toBeLessThanOrEqual(0.5);
    }
    if (row.label === "guess" || row.label === "perfect")
      expect(row.confirmed).toBeLessThanOrEqual(204);
  }
  expect(report[6].bias).toBeCloseTo(-0.3188, 4);
});

test("practice is descriptive only and every simulated run has a documented stop", () => {
  const report = scenarios.map(simulatePractice);
  expect(report.map((x) => x.boundary)).toEqual([2840, 4096, 21, 90, 107, 11, 1157, 4096]);
  for (const row of report)
    expect(row.histogram.reduce((sum, n) => sum + n, row.boundary)).toBe(pairs);
});
