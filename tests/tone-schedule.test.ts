import { expect, test } from "bun:test";
import { prepareTones, type ToneEvent } from "../src/audio/toneSchedule";
import { generate, levels, protocol } from "../src/domain/training/protocol";

const a: ToneEvent = {
  waveform: "sine",
  onsetMs: 0,
  durationMs: 400,
  attackMs: 12,
  releaseMs: 25,
  frequencyHz: 110,
  peakGain: 0.08,
};
const b: ToneEvent = { ...a, onsetMs: 600, frequencyHz: 880, peakGain: 0.16 };

test("one clock, two independent digital gains, no mutation across resume or replay", () => {
  const mutable = [{ ...a }, { ...b }];
  const plan = prepareTones(mutable, 35);
  mutable[0].peakGain = 1;
  mutable.pop();
  expect(plan.durationMs).toBe(1000);
  const scheduled = plan.scheduleAt(1, 48000);
  expect(scheduled.map((x) => [x.frequencyHz, x.peak])).toEqual([
    [110, (0.08 * 35) / 100],
    [880, (0.16 * 35) / 100],
  ]);
  for (const [i, t] of scheduled.entries()) {
    const start = 1.035 + i * 0.6;
    expect(t.at).toBeCloseTo(start, 12);
    expect(t.attackEnd).toBeCloseTo(start + 0.012, 12);
    expect(t.releaseStart).toBeCloseTo(start + 0.375, 12);
    expect(t.end).toBeCloseTo(start + 0.4, 12);
    expect(Object.isFrozen(t)).toBe(true);
  }
  expect(Object.isFrozen(scheduled)).toBe(true);
  expect(plan.scheduleAt(1, 48000)).toEqual(scheduled);
  expect(plan.scheduleAt(5, 48000)[1].at).toBeCloseTo(5.635, 12);
});

test("dense, nonoverlapping 1–32 tone plans through exactly 20 seconds", () => {
  const list = Array.from({ length: 32 }, (_, i) => ({ ...a, onsetMs: i * 625, durationMs: 625 }));
  const times = prepareTones(list, 100).scheduleAt(0, 44100);
  expect(times).toHaveLength(32);
  expect(times[31].end).toBeCloseTo(20.035, 12);
  expect(times[0].end).toBe(times[1].at);
  const triangle = prepareTones([{ ...a, durationMs: 37 }], 1).scheduleAt(0, 44100)[0];
  expect(triangle.attackEnd).toBe(triangle.releaseStart);
  expect(() => prepareTones([], 1)).toThrow(RangeError);
  expect(() => prepareTones([...list, { ...a, onsetMs: 20000 }], 1)).toThrow(RangeError);
  expect(() => prepareTones(new Array<ToneEvent>(2), 1)).toThrow(RangeError);
  expect(() => prepareTones([b, a], 35)).toThrow(RangeError);
  for (const volume of [0, 1.5, 101, NaN, Infinity])
    expect(() => prepareTones([a], volume)).toThrow(RangeError);
});

test("reject the whole list before a consumer sees any prefix", () => {
  const invalid = [
    { onsetMs: -1 },
    { onsetMs: 399.99 },
    { onsetMs: 19601 },
    { onsetMs: NaN },
    { onsetMs: Infinity },
    { frequencyHz: 109.99 },
    { frequencyHz: 881 },
    { frequencyHz: NaN },
    { frequencyHz: Infinity },
    { waveform: "square" },
    { durationMs: 0 },
    { durationMs: 36.99 },
    { durationMs: Infinity },
    { attackMs: 0 },
    { releaseMs: -1 },
    { attackMs: NaN },
    { releaseMs: Infinity },
    { peakGain: -1 },
    { peakGain: 0 },
    { peakGain: 0.16001 },
    { peakGain: NaN },
    { peakGain: Number.MIN_VALUE },
  ];
  const seen: number[] = [];
  for (const bad of invalid) {
    expect(() => {
      const plan = prepareTones([a, { ...b, ...bad } as ToneEvent], 35);
      for (const event of plan.scheduleAt(0, 48000)) seen.push(event.frequencyHz);
    }).toThrow(RangeError);
  }
  const plan = prepareTones([a, b], 35);
  for (const [time, rate] of [
    [NaN, 44100],
    [Infinity, 44100],
    [-1, 44100],
    [1e16, 44100],
    [0, 0],
    [0, NaN],
    [0, Infinity],
    [0, 1760],
    [0, 1700],
  ]) {
    expect(() => {
      for (const event of plan.scheduleAt(time, rate)) seen.push(event.frequencyHz);
    }).toThrow(RangeError);
  }
  expect(seen).toEqual([]);
});

for (const mode of ["practice", "assessment"] as const) {
  test(`v1 ${mode} reference vectors retain frequencies, fixed gain and timing`, () => {
    for (const level of levels) {
      const p = protocol(mode, level);
      expect(p).toMatchObject({
        protocolId: "pitch-direction",
        protocolVersion: 1,
        gainPolicy: "fixed",
        peakGain: 0.16,
        durationMs: 400,
        gapMs: 200,
        attackMs: 12,
        releaseMs: 25,
        waveform: "sine",
        replay: mode === "practice",
        feedback: mode === "practice" ? "immediate" : "final",
      });
      const pairs = generate(p, () => 0.5);
      expect(pairs).toHaveLength(mode === "assessment" ? 20 : 10);
      for (const { firstHz, secondHz } of pairs) {
        const events = [firstHz, secondHz].map((frequencyHz, i) => ({
          waveform: p.waveform,
          frequencyHz,
          onsetMs: i * (p.durationMs + p.gapMs),
          durationMs: p.durationMs,
          attackMs: p.attackMs,
          releaseMs: p.releaseMs,
          peakGain: p.peakGain,
        }));
        const [first, second] = prepareTones(events, 35).scheduleAt(0, 44100);
        expect([first.frequencyHz, second.frequencyHz]).toEqual([firstHz, secondHz]);
        const peak = (p.peakGain * 35) / 100;
        expect([first.peak, second.peak]).toEqual([peak, peak]);
        expect(first.end - first.at).toBeCloseTo(0.4, 12);
        expect(second.at - first.end).toBeCloseTo(0.2, 12);
        expect(second.end - second.at).toBeCloseTo(0.4, 12);
      }
    }
  });
}
