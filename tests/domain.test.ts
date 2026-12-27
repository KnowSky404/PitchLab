import { round } from "./practice-fixture";
import { practiceTargets, trends, recommend } from "../src/domain/training/analytics";
import { expect, test } from "bun:test";
import {
  midiToHz,
  hzToMidi,
  cents,
  transpose,
  semitones,
  note,
  nearest,
} from "../src/domain/music";
import { protocol, levels, generate, direction, type Level } from "../src/domain/training/protocol";
import { Training, comparable, summarize } from "../src/domain/training/session";

test("12-TET, fixed do and octave-sensitive error", () => {
  expect(note(60)).toMatchObject({ name: "C4", solfege: "Do", pitchClass: 0, octave: 4 });
  expect(note(60).frequency).toBeCloseTo(261.6255653, 6);
  expect(note(69).frequency).toBe(440);
  expect(note(81).frequency).toBe(880);
  expect(midiToHz(69, 442)).toBe(442);
  expect(cents(880, 440)).toBe(1200);
  expect(cents(220, 440)).toBe(-1200);
  expect(nearest(880).pitchClass).toBe(nearest(440).pitchClass);
  expect(nearest(transpose(440, -24)).errorCents).toBeCloseTo(-24, 10);
  expect(nearest(semitones(440, 1)).name).toBe("A♯4");
  expect(nearest(transpose(440, 51)).errorCents).toBeCloseTo(-49, 9);
  expect(note(0).name).toBe("C-1");
  expect(note(127).name).toBe("G9");
  for (let m = 0; m <= 127; m += 0.25) expect(hzToMidi(midiToHz(m))).toBeCloseTo(m, 10);
  for (const f of [0, -1, Infinity, NaN, -Infinity]) {
    expect(() => hzToMidi(f)).toThrow();
    expect(() => cents(440, f)).toThrow();
    expect(() => transpose(f, 5)).toThrow();
    expect(() => midiToHz(69, f)).toThrow();
  }
  for (const n of [-1, 128, 0.1, Infinity, NaN]) expect(() => note(n)).toThrow();
});
function seeded(seed = 12) {
  return () => {
    seed = (Math.imul(1664525, seed) + 1013904223) >>> 0;
    return seed / 2 ** 32;
  };
}
for (const level of levels)
  test(`independent references, balanced directions at ${level}`, () => {
    const p = protocol("assessment", level);
    expect(generate(p, seeded())).toEqual(generate(p, seeded()));
    // Vary only the shuffle. Identical draws must give identical references regardless of sign.
    const draws = seeded();
    const fixed = Array.from({ length: 20 }, draws);
    const sample = (shuffle: number) => {
      let i = -19;
      return generate(p, () => (i++ < 0 ? shuffle : fixed[i - 1]));
    };
    const a = sample(0),
      b = sample(0.999);
    expect(a.map(direction)).not.toEqual(b.map(direction));
    expect(a.map((t) => t.firstHz)).toEqual(b.map((t) => t.firstHz));
    for (const random of [seeded(), () => 0, () => 1 - Number.EPSILON]) {
      const trials = generate(p, random);
      expect(trials.filter((t) => direction(t) === "higher")).toHaveLength(10);
      for (const t of trials) {
        expect(Math.min(t.firstHz, t.secondHz)).toBeGreaterThanOrEqual(110);
        expect(Math.max(t.firstHz, t.secondHz)).toBeLessThanOrEqual(880);
        expect(cents(t.secondHz, t.firstHz)).toBeCloseTo(t.signedCents, 8);
        expect(Math.abs(t.signedCents)).toBe(level);
      }
    }
  });
test("custom ranges must have common support", () => {
  expect(() => protocol("practice", 1200, { minHz: 220, maxHz: 440 })).toThrow();
  expect(
    generate(protocol("practice", 100, { minHz: 300, maxHz: 400 }), seeded()).every(
      (t) => t.secondHz >= 300 && t.secondHz <= 400,
    ),
  ).toBe(true);
});
let now = 0;
const clock = { now: () => now, iso: () => new Date(now).toISOString() };
test("practice replay preserves stimuli, ignores duplicates and separates omissions", () => {
  const s = new Training(protocol("practice", 50), 35, "id", seeded(), clock);
  s.answer("lower");
  const t = s.play();
  expect(s.play()).toBeUndefined();
  s.answer("lower");
  expect(t?.response).toBeNull();
  s.played();
  expect(s.play()).toBe(t);
  s.played();
  now += 150;
  s.answer("higher");
  s.answer("lower");
  expect(s.current).toMatchObject({ response: "higher", replayCount: 1, responseTimeMs: 150 });
  expect(s.state).toBe("feedback");
  s.next();
  s.play();
  s.stop("cancelled");
  s.played();
  expect(s.snapshot().status).toBe("invalid");
  expect(s.snapshot().summary).toMatchObject({ answered: 1, omissions: 9, invalid: 1 });
  expect(summarize([], 10).accuracy).toBeNull();
  expect(summarize(s.snapshot().trials.slice(1), 1).accuracy).toBeNull();
});
test("standard assessment, comparability and scoring", () => {
  const s = new Training(protocol("assessment", 25), 35, "id", seeded(), clock);
  for (let i = 0; i < 20; i++) {
    expect(s.state).toBe("ready");
    s.play();
    s.played();
    expect(s.play()).toBeUndefined();
    now += 100 + i;
    s.answer("higher");
    s.answer("lower");
  }
  s.stop("abandoned");
  const a = s.snapshot();
  expect(a.summary).toMatchObject({
    accuracy: 0.5,
    correct: 10,
    medianMs: 109.5,
    meanMs: 109.5,
    omissions: 0,
  });
  expect(a.durationMs).toBe(2190);
  expect(comparable(a, a)).toBe(true);
  for (const b of [
    { volume: 40 },
    { status: "abandoned" as const },
    { protocol: protocol("practice", 25) },
    { protocol: protocol("assessment", 50) },
    { protocol: protocol("assessment", 25, { minHz: 220, maxHz: 800 }) },
  ])
    expect(comparable(a, { ...a, ...b })).toBe(false);
});
test("trends and recommendation require comparable completed results", () => {
  const session = (volume: number, correct: number, level: Level = 200) => {
    const s = new Training(protocol("practice", level), volume, "test", seeded(), clock);
    for (let i = 0; i < 10; i++) {
      const pair = s.play();
      if (!pair) throw new Error("Expected stimulus");
      const answer = direction(pair);
      s.played();
      s.answer(i < correct ? answer : answer === "higher" ? "lower" : "higher");
      s.next();
    }
    return s.snapshot();
  };
  const a = session(30, 9),
    b = session(30, 10),
    c = session(40, 10);
  const rows = [a, c, b];
  expect(trends(rows)).toEqual([[a, b]]);
  expect(recommend(rows, 90).next).toBe(100);
  expect(recommend(rows, 100).next).toBe(200);
  expect(recommend([a, c], 90).next).toBe(200);
  expect(recommend([a, { ...b, status: "incomplete" }], 90).next).toBe(200);
  const floor = [session(30, 9, 10), session(30, 10, 10)];
  expect(recommend(floor, 90)).toMatchObject({ next: 10, advanced: false, goalMet: true });
  expect(recommend(floor, 95)).toMatchObject({ next: 10, advanced: false, goalMet: false });
  expect(recommend(floor.slice(0, 1), 90)).toMatchObject({
    next: 10,
    advanced: false,
    goalMet: false,
  });
  expect(recommend([session(30, 9, 25), session(30, 10, 25)], 89)).toMatchObject({
    next: 10,
    advanced: true,
    goalMet: true,
  });
  expect(recommend([], 90)).toMatchObject({ next: 1200, advanced: false, goalMet: false });
});

test("preserve a restored practice target in the preset menu without duplicating presets", () => {
  expect(practiceTargets(95)).toEqual([60, 70, 80, 90, 95, 100]);
  expect(practiceTargets(60)).toEqual([60, 70, 80, 90, 100]);
  expect(practiceTargets(81)).toEqual([60, 70, 80, 81, 90, 100]);
});

test("goal evidence is the newest matching practice pair, without changing the source", () => {
  const latest = round(10, 9);
  const earlier = round(1, 8);
  const extras = [
    round(9, 20, 200, 35, "assessment"),
    round(8, 10, 100),
    round(7, 10, 200, 36),
    { ...round(6, 10), gain: latest.gain / 2 },
    { ...round(5, 10), protocol: protocol("practice", 200, { minHz: 120, maxHz: 880 }) },
    ...(["incomplete", "abandoned", "invalid"] as const).map((status, i) => ({
      ...round(4 - i, 10),
      status,
    })),
  ];
  const rows = [latest, ...extras, earlier, round(0, 10)];
  const before = structuredClone(rows);
  expect(recommend(rows, 89)).toMatchObject({
    evidence: [
      { correct: 9, answered: 10 },
      { correct: 8, answered: 10 },
    ],
    goalMet: false,
    next: 200,
  });
  expect(recommend(rows, 80)).toMatchObject({ goalMet: true, next: 100 });
  expect(recommend([latest, ...extras], 90).evidence).toEqual([{ correct: 9, answered: 10 }]);
  expect(recommend([extras[0], ...extras.slice(-3)], 90).evidence).toEqual([]);
  expect(rows).toEqual(before);
});
