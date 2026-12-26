import { expect, test } from "bun:test";
import { prepareTones } from "../src/audio/toneSchedule";
import { midiToHz } from "../src/domain/music";
import { intervals, prompt, type Interval } from "../src/domain/training/intervals";
import { balancedPractice } from "../src/domain/training/twoChoicePractice";

const sizes = ["two", "three"] as const;
const expected = { third: 3, fourth: 5, fifth: 7 } as const;

for (const size of sizes) {
  const rules = intervals[size];
  const count = size === "two" ? 8 : 12;
  const choices: Interval[] = size === "two" ? ["third", "fifth"] : ["third", "fourth", "fifth"];

  test(`${size}: exact signed ratios and shared timing for every transposition`, () => {
    expect(rules.choices).toEqual(choices);
    for (const choice of choices)
      for (let root = 48; root <= 71; root++) {
        const pair = prompt(root, choice);
        expect(Object.isFrozen(pair) && pair.every(Object.isFrozen)).toBe(true);
        expect(rules.identify(pair)).toBe(choice);
        expect(pair.map((t) => t.midi)).toEqual([root, root + expected[choice]]);
        expect(pair[0].frequencyHz).toBe(440 * 2 ** ((root - 69) / 12));
        expect(pair[1].frequencyHz / pair[0].frequencyHz).toBeCloseTo(
          2 ** (expected[choice] / 12),
          12,
        );
        const [a, b] = prepareTones(pair, 35).scheduleAt(1, 44100);
        expect(b.at - a.end).toBeCloseTo(0.2, 10);
        expect(b.stopAt - a.at).toBeCloseTo(1, 10);
        for (const e of [a, b]) {
          expect(e.end - e.at).toBeCloseTo(0.4, 10);
          expect(e.attackEnd - e.at).toBeCloseTo(0.012, 10);
          expect(e.end - e.releaseStart).toBeCloseTo(0.025, 10);
          expect(e.peak).toBeCloseTo(0.042, 10);
        }
      }
  });

  test(`${size}: equal starting distributions, ending pitch alone can beat uniform guessing`, () => {
    const pairs = choices.flatMap((choice) =>
      Array.from({ length: 24 }, (_, n) => prompt(n + 48, choice)),
    );
    // Before earlier outcomes are known, these cells are equally likely at each position.
    function bestCorrect(index: 0 | 1) {
      const bins = new Map<number, Map<Interval, number>>();
      for (const pair of pairs) {
        const pitch = pair[index].frequencyHz;
        const counts = bins.get(pitch) ?? new Map<Interval, number>();
        const choice = rules.identify(pair);
        counts.set(choice, (counts.get(choice) ?? 0) + 1);
        bins.set(pitch, counts);
      }
      return [...bins.values()].reduce((total, counts) => total + Math.max(...counts.values()), 0);
    }
    expect(pairs).toHaveLength(24 * choices.length);
    expect(bestCorrect(0)).toBe(24);
    expect(bestCorrect(1)).toBe(28);
  });

  test(`${size}: four of each category and every root reachable at every position`, () => {
    // For each item, take just the swap that moves it to the selected position.
    for (let from = 0; from < count; from++)
      for (let to = 0; to < count; to++) {
        const words = Array.from({ length: count }, () => 0);
        words[from] = 23;
        for (let i = count - 1; i > 0; i--)
          words.push(i === Math.max(from, to) ? Math.min(from, to) : i);
        let k = 0;
        const r = rules.start(20, () => words[k++]);
        expect(k).toBe(count * 2 - 1);
        expect(r.prompts[to][0].midi).toBe(71);
        expect(rules.identify(r.prompts[to])).toBe(choices[Math.floor(from / 4)]);
        const labels = r.prompts.map(rules.identify);
        for (const choice of choices) expect(labels.filter((x) => x === choice)).toHaveLength(4);
      }
    for (let root = 0; root < 24; root++) {
      const r = rules.start(35, () => root);
      expect(r.prompts.every((pair) => pair[0].midi === 48 + root)).toBe(true);
    }
  });

  test(`${size}: exact replays, one feedback per answer and no aggregate`, () => {
    let r = rules.start(32, () => 0);
    expect(r.protocolId).toBe("interval-identification");
    expect(r.version).toBe(1);
    expect(Object.isFrozen(r.choices) && Object.isFrozen(r.prompts)).toBe(true);
    expect(r.prompts).toHaveLength(count);
    for (let index = 0; index < count; index++) {
      expect(r.index).toBe(index);
      expect(r.response).toBeUndefined();
      const pair = r.prompts[index];
      for (let k = 0; k <= 2; k++) {
        expect(r.replays).toBe(k);
        expect(r.prompts[index]).toBe(pair);
        expect(rules.feedback(r)).toBeNull();
        expect(() => rules.answer(r, "third")).toThrow();
        r = rules.ended(r);
        expect(rules.feedback(r)).toBeNull();
        expect(() => rules.ended(r)).toThrow();
        if (k < 2) r = rules.playMore(r);
      }
      expect(() => rules.playMore(r)).toThrow();
      const choice = choices[index % choices.length];
      r = rules.answer(r, choice);
      const target = rules.identify(pair);
      expect(rules.feedback(r)).toEqual({
        target,
        choice,
        correct: target === choice,
        semitones: expected[target],
      });
      expect(() => rules.answer(r, choice)).toThrow();
      if (index < count - 1) r = rules.playMore(r);
    }
    expect(r.phase).toBe("done");
    expect(r).not.toHaveProperty("score");
    expect(r).not.toHaveProperty("answers");
    expect(() => rules.playMore(r)).toThrow();
  });
}

test("reject malformed notes, altered ratios, downward movement and mixed choice sets", () => {
  const { two, three } = intervals;
  for (const n of [47, 72, 51.5, NaN, Infinity]) expect(() => prompt(n, "third")).toThrow();
  expect(() => prompt(48, "other" as Interval)).toThrow();
  const [a, b] = prompt(60, "third");
  expect(() => two.identify([b, a])).toThrow();
  expect(() => two.identify([a, a])).toThrow();
  expect(() => three.identify([a, { ...b, midi: 64, frequencyHz: midiToHz(64) }])).toThrow();
  for (const frequencyHz of [0, NaN, Infinity, b.frequencyHz + 1e-7])
    expect(() => three.identify([a, { ...b, frequencyHz }])).toThrow();
  expect(() => two.identify(prompt(48, "fourth"))).toThrow();
  const r = two.ended(two.start(10, () => 0));
  expect(() => two.answer(r, "fourth")).toThrow();
  expect(() => three.answer(r, "fourth")).toThrow();
  expect(() => three.playMore(r)).toThrow();
  expect(() => three.feedback(two.answer(r, "third"))).toThrow();
  expect(() => balancedPractice("bad", ["a", "a", "b"], () => [a, b])).toThrow();
});

test("invalid and exhausted draws fail closed, including the incomplete tail for 24 starts", () => {
  const rules = intervals.three;
  for (const draw of [NaN, -1, 2 ** 32, 2.1, 2 ** 32 - 1])
    expect(() => rules.start(50, () => draw)).toThrow();
  let k = 0;
  const r = rules.start(35, () => (k++ === 0 ? 2 ** 32 - 1 : 23));
  expect(k).toBe(24);
  expect(r.prompts.every(([a]) => a.midi === 71)).toBe(true);
});
