import { expect, test } from "bun:test";
import { prepareTones } from "../src/audio/toneSchedule";
import {
  type Pattern,
  answer,
  ended,
  feedback,
  finishMs,
  patternsOf,
  playMore,
  prompt,
  start,
} from "../src/domain/training/patterns";

const patterns = ["steady", "delayed"] as const;
test("all four rhythm pairs share the same envelope, separator and six-second deadline", () => {
  expect(finishMs).toBe(6000);
  for (const first of patterns)
    for (const second of patterns) {
      const events = prompt(first, second);
      expect(Object.isFrozen(events) && events.every(Object.isFrozen)).toBe(true);
      expect(patternsOf(events)).toEqual({
        first,
        second,
        choice: first === second ? "same" : "different",
      });
      const beats = [0, 1, first === "steady" ? 2 : 2.5, 3, 5, 6, second === "steady" ? 7 : 7.5, 8];
      for (const rate of [44100, 48000, 96000]) {
        const schedule = prepareTones(events, 35, finishMs).scheduleAt(3, rate);
        expect(schedule).toHaveLength(8);
        const origin = schedule[0].at;
        for (const [i, e] of schedule.entries()) {
          expect(e.at - origin).toBeCloseTo((beats[i] * 2) / 3, 10);
          expect(e.frequencyHz).toBe(440);
          expect(e.peak).toBeCloseTo(0.042, 10);
          expect(e.attackEnd - e.at).toBeCloseTo(0.012, 10);
          expect(e.end - e.releaseStart).toBeCloseTo(0.025, 10);
          expect(e.end - e.at).toBeCloseTo(0.06, 10);
          if (i) expect(e.at).toBeGreaterThan(schedule[i - 1].stopAt);
          if (i < 7) expect(e.stopAt).toBe(e.end);
        }
        expect(schedule[4].at - schedule[3].at).toBeCloseTo(4 / 3, 10);
        expect(schedule[7].stopAt - origin).toBeCloseTo(6, 10);
        expect(schedule[7].stopAt - schedule[7].end).toBeCloseTo(2 / 3 - 0.06, 10);
      }
    }
});

test("40320 shuffle paths cover 2520 equally weighted orders, two each AA BB AB BA", () => {
  const orders = new Map<string, number>();
  for (let path = 0; path < 40320; path++) {
    let n = path,
      range = 8;
    const block = start(35, () => {
      const j = n % range;
      n = Math.floor(n / range--);
      return j;
    });
    const key = block.prompts
      .map((events) => {
        const { first, second } = patternsOf(events);
        return (first === "steady" ? "A" : "B") + (second === "steady" ? "A" : "B");
      })
      .join(" ");
    orders.set(key, (orders.get(key) ?? 0) + 1);
  }
  expect(orders.size).toBe(2520);
  const positions = Array.from({ length: 8 }, () => ({ AA: 0, BB: 0, AB: 0, BA: 0 }));
  for (const [key, count] of orders) {
    expect(count).toBe(16);
    const order = key.split(" ") as (keyof (typeof positions)[number])[];
    for (const [i, pair] of order.entries()) positions[i][pair]++;
    expect(order.sort().join(" ")).toBe("AA AA AB AB BA BA BB BB");
  }
  for (const counts of positions) expect(counts).toEqual({ AA: 630, BB: 630, AB: 630, BA: 630 });
});

test("replays reuse the prompt and only the current answer unlocks feedback", () => {
  let r = start(35, () => 0);
  expect(r.protocolId).toBe("rhythm-patterns");
  expect(r.version).toBe(1);
  for (let i = 0; i < 8; i++) {
    expect(r.index).toBe(i);
    expect(r.response).toBeUndefined();
    const original = r.prompts[i];
    for (let k = 0; k < 3; k++) {
      expect(r.prompts[i]).toBe(original);
      expect(r.replays).toBe(k);
      expect(feedback(r)).toBeNull();
      expect(() => answer(r, "same")).toThrow();
      r = ended(r);
      expect(feedback(r)).toBeNull();
      if (k < 2) r = playMore(r);
    }
    expect(() => playMore(r)).toThrow();
    const span = original[6].onsetMs - original[2].onsetMs;
    const same = Math.abs(span - 10000 / 3) < 1e-9;
    const response = i % 2 ? "different" : "same";
    r = answer(r, response);
    expect(feedback(r)?.correct).toBe(same === (response === "same"));
    expect(() => answer(r, response)).toThrow();
    if (i < 7) r = playMore(r);
  }
  expect(r.phase).toBe("done");
  expect(r).not.toHaveProperty("score");
  expect(r).not.toHaveProperty("answers");
  expect(() => playMore(r)).toThrow();
});

test("malformed timing, random-source failure and unrecognized patterns fail closed", () => {
  const a = prompt("steady", "delayed");
  expect(() => prompt("other" as Pattern, "steady")).toThrow();
  expect(() => prompt("steady", "constructor" as Pattern)).toThrow();
  expect(() => patternsOf(a.slice(1))).toThrow();
  for (let i = 0; i < 8; i++)
    expect(() =>
      patternsOf(a.map((e, j) => (i === j ? { ...e, onsetMs: e.onsetMs + 0.001 } : e))),
    ).toThrow();
  expect(() => start(0, () => 0)).toThrow();
  expect(() => start(35, () => 2 ** 32 - 1)).toThrow();
});
