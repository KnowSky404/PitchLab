import { test, expect } from "bun:test";
import { prepareTones } from "../src/audio/toneSchedule";
import {
  answer,
  choices,
  ended,
  feedback,
  playMore,
  preview,
  results,
  start,
  type NoteSet,
  type Round,
  type Target,
} from "../src/domain/training/guidedNotes";

const zero = () => 0;
const sets = ["two", "three"] as const;
const modes = ["practice", "assessment"] as const;
const pitch = (m: number) => 440 * 2 ** ((m - 69) / 12);

test("C4 and all octave-four targets keep the same waveform, duration, timing and peak", () => {
  expect(choices("two")).toEqual([64, 67]);
  expect(choices("three")).toEqual([62, 65, 69]);
  for (const set of sets) {
    const r = start(set, "assessment", 35, zero);
    for (const pair of r.pairs) {
      const [a, b] = pair;
      expect(a.midi).toBe(60);
      expect(a.frequencyHz).toBeCloseTo(261.6255653006, 8);
      expect(choices(set)).toContain(b.midi);
      expect(b.frequencyHz).toBe(pitch(b.midi));
      expect(Object.isFrozen(pair) && pair.every(Object.isFrozen)).toBe(true);
      for (const tone of pair) {
        const example = preview(set, tone.midi);
        expect(example).toEqual([{ ...tone, onsetMs: 0 }]);
        expect(tone.waveform).toBe("sine");
        expect(tone.peakGain).toBe(0.12);
      }
      const scheduled = prepareTones(pair, r.volume).scheduleAt(1, 48000);
      expect(scheduled[1].at - scheduled[0].end).toBeCloseTo(0.2, 10);
      for (const tone of scheduled) {
        expect(tone.end - tone.at).toBeCloseTo(0.4, 10);
        expect(tone.attackEnd - tone.at).toBeCloseTo(0.012, 10);
        expect(tone.end - tone.releaseStart).toBeCloseTo(0.025, 10);
        expect(tone.peak).toBeCloseTo(0.12 * 0.35, 12);
      }
    }
  }
});

test("all 8! Fisher–Yates paths yield 70 equally weighted balanced two-note orders", () => {
  const counts = new Map<string, number>();
  const draws: number[] = [];
  function enumerate(n: number) {
    if (n === 1) {
      let i = 0;
      const order = start("two", "practice", 15, () => draws[i++])
        .pairs.map((pair) => pair[1].midi)
        .join(",");
      counts.set(order, (counts.get(order) ?? 0) + 1);
      return;
    }
    for (let j = 0; j < n; j++) {
      draws.push(j);
      enumerate(n - 1);
      draws.pop();
    }
  }
  enumerate(8);
  expect(counts.size).toBe(70);
  expect([...new Set(counts.values())]).toEqual([576]);
});

test("uint32 rejection is bounded and invalid protocols, controls or sources fail closed", () => {
  let calls = 0;
  const rejected = start("three", "practice", 35, () => (calls++ === 0 ? 2 ** 32 - 1 : 0));
  expect(calls).toBe(12);
  expect(rejected).toEqual(start("three", "practice", 35, zero));
  calls = 0;
  expect(() =>
    start("three", "assessment", 35, () => {
      calls++;
      return 2 ** 32 - 1;
    }),
  ).toThrow();
  expect(calls).toBe(32);
  for (const x of [-1, NaN, 2 ** 32, 0.1, Infinity])
    expect(() => start("two", "practice", 35, () => x)).toThrow();
  for (const x of [0, -1, 1.5, 101, NaN, Infinity])
    expect(() => start("two", "practice", x, zero)).toThrow();
  expect(() => start("four" as NoteSet, "practice", 35, zero)).toThrow();
  expect(() => start("two", "training" as "practice", 35, zero)).toThrow();
  expect(() => preview("three", 64)).toThrow();
  expect(() => preview("two", 69)).toThrow();
});

test("only a live, finished playback accepts one member of its set, practice replays reuse the original pair", () => {
  const block = start("two", "practice", 35, zero);
  expect(() => answer(block, 64)).toThrow();
  expect(() => playMore(block)).toThrow();
  const ready = ended(block);
  expect(() => ended(ready)).toThrow();
  expect(() => answer(ready, 65)).toThrow();
  const replay = playMore(ready);
  const second = playMore(ended(replay));
  expect(second.pairs[0]).toBe(block.pairs[0]);
  expect(second.replays).toBe(2);
  expect(() => playMore(ended(second))).toThrow();
  const next = answer(ended(second), 64);
  expect(() => answer(next, 67)).toThrow();
  expect(playMore(next).replays).toBe(0);
  expect(() => playMore(ended(start("three", "assessment", 20, zero)))).toThrow();
});

function complete(r: Round, choose: (target: Target) => Target) {
  while (r.phase !== "done") {
    if (r.phase === "next") r = playMore(r);
    const target = r.pairs[r.answers.length][1].midi;
    const choice = choose(target);
    expect(results(r)).toBeNull();
    expect(feedback(ended(r))).toBeNull();
    r = answer(ended(r), choice);
    if (r.phase !== "done") expect(results(r)).toBeNull();
    if (r.mode === "practice" || r.phase === "done")
      expect(feedback(r)).toEqual({ target, choice });
    else expect(feedback(r)).toBeNull();
  }
  return r;
}
for (const set of sets)
  for (const mode of modes)
    test(`${set} · ${mode} counts, error attribution, omissions and complete-only reports`, () => {
      const block = start(set, mode, 35, zero);
      const notes = choices(set);
      const repeats = mode === "practice" ? 4 : 8;
      expect(block.pairs.length).toBe(notes.length * repeats);
      for (const selection of notes) {
        const done = complete(block, () => selection);
        const result = results(done);
        expect(result?.correct).toBe(repeats);
        expect(result?.n).toBe(notes.length * repeats);
        for (const row of result?.rows ?? []) {
          expect(row.n).toBe(repeats);
          expect(row.errors).toBe(row.target === selection ? 0 : repeats);
          for (const m of row.mistakes) expect(m.count).toBe(m.choice === selection ? repeats : 0);
        }
        expect(() => playMore(done)).toThrow();
        expect(() => answer(done, selection)).toThrow();
        expect(results({ ...done, answers: done.answers.slice(1) })).toBeNull();
        expect(results({ ...done, answers: [60 as Target, ...done.answers.slice(1)] })).toBeNull();
      }
      expect(results(complete(block, (m) => m))?.correct).toBe(block.pairs.length);
    });
