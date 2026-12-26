import { test, expect } from "bun:test";
import {
  starts,
  start,
  prompt,
  distances,
  ended,
  feedback,
  answer,
  playMore,
  type Position,
  type Start,
} from "../src/domain/training/relativeDistance";
import { prepareTones } from "../src/audio/toneSchedule";

const orders = ["first", "second"] as const;
// The proposed 32-item assessment stays outside production. These controls are
// properties of the full fixture only, not of a short random practice run.
const fixture = orders.flatMap((larger) =>
  starts.flatMap((a) => starts.map((b) => ({ larger, tones: prompt(a, b, larger) }))),
);
test("all 32 schedules, exact signed ratios, gap, shared gain and common timing", () => {
  expect(fixture).toHaveLength(32);
  for (const { larger, tones } of fixture) {
    expect(distances(tones).larger).toBe(larger);
    for (const offset of [0, 2]) {
      const a = tones[offset],
        b = tones[offset + 1];
      const delta = (larger === "first") === (offset === 0) ? 7 : 3;
      expect(Math.abs(a.midi - b.midi)).toBe(delta);
      expect(b.frequencyHz / a.frequencyHz).toBeCloseTo(
        2 ** ((Math.sign(b.midi - a.midi) * delta) / 12),
        12,
      );
    }
    const events = prepareTones(tones, 35).scheduleAt(1, 48000);
    expect(tones.map((t) => t.onsetMs)).toEqual([0, 600, 1600, 2200]);
    for (const t of events) {
      expect(t.end - t.at).toBeCloseTo(0.4, 10);
      expect(t.attackEnd - t.at).toBeCloseTo(0.012, 10);
      expect(t.end - t.releaseStart).toBeCloseTo(0.025, 10);
      expect(t.peak).toBeCloseTo(0.042, 10);
    }
    expect(events[2].at - events[1].end).toBeCloseTo(0.6, 10);
  }
});
test("every static binary classifier of only both starts or only both ends scores 16/32", () => {
  for (const k of [0, 1]) {
    const observations = fixture.map(({ larger, tones }) => ({
      bit: 1 << (starts.indexOf(tones[k].midi) * 4 + starts.indexOf(tones[k + 2].midi)),
      first: larger === "first",
    }));
    for (const first of [true, false])
      expect(new Set(observations.filter((x) => x.first === first).map((x) => x.bit)).size).toBe(
        16,
      );
    for (let rule = 0; rule < 65536; rule++) {
      let correct = 0;
      for (const { bit, first } of observations) if (Boolean(rule & bit) === first) correct++;
      if (correct !== 16) throw Error("Endpoint cue");
    }
  }
});
test("independent cue check prevents interpreting this as a distance assessment", () => {
  const best = (project: (p: number[]) => number[]) => {
    const bins = new Map<string, [number, number]>();
    for (const item of fixture) {
      const key = project(item.tones.map((t) => t.midi)).join(",");
      const counts = bins.get(key) ?? [0, 0];
      counts[item.larger === "first" ? 0 : 1]++;
      bins.set(key, counts);
    }
    return [...bins.values()].reduce((total, [x, y]) => total + Math.max(x, y), 0);
  };
  expect(best(([a, b, c, d]) => [Math.sign(b - a), Math.sign(d - c)])).toBe(16);
  expect(best(([a, b, c, d]) => [a, c, Math.sign(b - a), Math.sign(d - c)])).toBe(28);
  expect(best((p) => p.map((n) => p.filter((x) => x < n).length))).toBe(24);
  // A single pair crossing the gap between low and high groups reveals the answer.
  for (const {
    tones: [a, b],
    larger,
  } of fixture)
    expect(a.midi < 65 !== b.midi < 65).toBe(larger === "first");
});
test("practice has fresh starts with replacement and four of each order, no answer while playing or before responding", () => {
  let i = 0;
  const draws = [0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 0];
  let r = start(35, () => draws[i++] ?? 0);
  expect(r.prompts.map(([a, , b]) => [a.midi, b.midi]).some(([a, b]) => a === b)).toBe(true);
  for (const order of orders)
    expect(r.prompts.filter((t) => distances(t).larger === order)).toHaveLength(4);
  for (let k = 0; k < 8; k++) {
    expect(r.index).toBe(k);
    expect(r.replays).toBe(0);
    expect(() => answer(r, "first")).toThrow();
    const original = r.prompts[k];
    r = ended(r);
    expect(feedback(r)).toBeNull();
    r = ended(playMore(ended(playMore(r))));
    expect(() => playMore(r)).toThrow();
    expect(r.prompts[k]).toBe(original);
    r = answer(r, "first");
    expect(feedback(r)?.correct).toBe(distances(original).larger === "first");
    expect(() => answer(r, "second")).toThrow();
    if (k < 7) r = playMore(r);
  }
  expect(r.phase).toBe("done");
  expect(() => playMore(r)).toThrow();
});
test("invalid input and scheduling truth are rejected", () => {
  expect(() => start(0, () => 0)).toThrow();
  expect(() => start(10, () => NaN)).toThrow();
  expect(() => start(10, () => 2 ** 32 - 1)).toThrow();
  expect(() => prompt(61 as Start, 60, "first")).toThrow();
  expect(() => prompt(60, 63, "bad" as Position)).toThrow();
  const [a, b, c, d] = fixture[0].tones;
  expect(() => distances([a, { ...b, frequencyHz: b.frequencyHz + 0.0000001 }, c, d])).toThrow();
  expect(() => distances([a, b, a, b])).toThrow();
});
