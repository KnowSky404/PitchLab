import { expect, test } from "bun:test";
import { prepareTones } from "../src/audio/toneSchedule";
import {
  answer,
  bpm,
  ended,
  feedback,
  finishMs,
  playMore,
  prompt,
  start,
  timingOf,
  type Timing,
} from "../src/domain/training/beat";
import { sample, twoChoicePractice } from "../src/domain/training/twoChoicePractice";

test("both probes follow the same 90 BPM grid and common audio-clock deadline", () => {
  expect(bpm).toBe(90);
  expect(finishMs).toBeCloseTo(10000 / 3, 10);
  for (const timing of ["early", "late"] as const) {
    const list = prompt(timing);
    expect(timingOf(list)).toBe(timing);
    expect(list).toHaveLength(5);
    expect(Object.isFrozen(list)).toBe(true);
    expect(list.every(Object.isFrozen)).toBe(true);
    const sign = timing === "early" ? -1 : 1;
    expect(list[4].onsetMs - 8000 / 3).toBeCloseTo((sign * 500) / 3, 9);
    for (const rate of [44100, 48000, 96000]) {
      const plan = prepareTones(list, 35, finishMs);
      expect(plan.durationMs).toBe(finishMs);
      const events = plan.scheduleAt(4, rate);
      for (const [i, event] of events.entries()) {
        expect(event.at - events[0].at).toBeCloseTo(((i + (i === 4 ? sign / 4 : 0)) * 2) / 3, 10);
        expect(event.frequencyHz).toBe(440);
        expect(event.peak).toBeCloseTo(0.042, 10);
        expect(event.end - event.at).toBeCloseTo(0.06, 10);
        expect(event.attackEnd - event.at).toBeCloseTo(0.012, 10);
        expect(event.end - event.releaseStart).toBeCloseTo(0.025, 10);
        if (i < 4) expect(event.stopAt).toBe(event.end);
        if (i > 0) expect(event.at).toBeGreaterThan(events[i - 1].stopAt);
      }
      expect(events[4].stopAt - events[0].at).toBeCloseTo(10 / 3, 10);
      expect(events[4].stopAt - events[4].end).toBeCloseTo(
        timing === "early" ? 0.7733333333333333 : 0.44,
        10,
      );
    }
  }
});

test("all 40320 indexed shuffle paths give 70 balanced orders with equal multiplicity", () => {
  const orders = new Map<string, number>();
  for (let path = 0; path < 40320; path++) {
    let n = path,
      range = 8;
    const r = start(35, () => {
      const index = n % range;
      n = Math.floor(n / range--);
      return index;
    });
    const key = r.prompts.map((p) => (timingOf(p) === "early" ? "E" : "L")).join("");
    orders.set(key, (orders.get(key) ?? 0) + 1);
  }
  expect(orders.size).toBe(70);
  expect(
    [...orders.entries()].every(([key, count]) => key.split("E").length === 5 && count === 576),
  ).toBe(true);
});

test("one response only after playback, identical replays, feedback from actual onset and no totals", () => {
  let r = start(32, () => 0);
  expect(r.protocolId).toBe("beat");
  expect(r.version).toBe(1);
  expect(Object.isFrozen(r.prompts)).toBe(true);
  for (let i = 0; i < 8; i++) {
    expect(r.index).toBe(i);
    expect(r.response).toBeUndefined();
    expect(r.replays).toBe(0);
    expect(feedback(r)).toBeNull();
    expect(() => answer(r, "early")).toThrow();
    const original = r.prompts[i];
    r = ended(r);
    expect(() => ended(r)).toThrow();
    expect(() => answer(r, "other" as Timing)).toThrow();
    for (let k = 0; k < 2; k++) {
      r = playMore(r);
      expect(r.prompts[i]).toBe(original);
      expect(() => playMore(r)).toThrow();
      expect(() => answer(r, "early")).toThrow();
      r = ended(r);
      expect(feedback(r)).toBeNull();
    }
    expect(() => playMore(r)).toThrow();
    const response = i % 2 ? "early" : "late";
    r = answer(r, response);
    const timing = original[4].onsetMs < 8000 / 3 ? "early" : "late";
    expect(feedback(r)).toEqual({ timing, correct: timing === response });
    expect(() => answer(r, response)).toThrow();
    if (i < 7) r = playMore(r);
  }
  expect(r.phase).toBe("done");
  expect(r).not.toHaveProperty("score");
  expect(r).not.toHaveProperty("answers");
  expect(() => playMore(r)).toThrow();
});

test("reject malformed prompts, unknown conditions and exhausted or invalid random words", () => {
  const list = prompt("late");
  expect(() => prompt("other" as Timing)).toThrow();
  expect(() => timingOf(list.slice(1))).toThrow();
  for (const i of [0, 1, 2, 3, 4])
    expect(() =>
      timingOf(list.map((t, k) => (i === k ? { ...t, onsetMs: t.onsetMs + 0.01 } : t))),
    ).toThrow();
  for (const value of [0, 101, 1.5, NaN]) expect(() => start(value, () => 0)).toThrow();
  for (const value of [-1, 2 ** 32, 1.5, NaN]) expect(() => start(5, () => value)).toThrow();
  let calls = 0;
  expect(() =>
    start(10, () => {
      calls++;
      return 2 ** 32 - 1;
    }),
  ).toThrow();
  expect(calls).toBe(33);
  let draws = 0;
  expect(sample(7, () => (++draws === 1 ? 2 ** 32 - 1 : 6))).toBe(6);
  expect(draws).toBe(2);
  expect(() => sample(0, () => 0)).toThrow();
  expect(() => twoChoicePractice("invalid", ["late", "late"], prompt)).toThrow();
});
