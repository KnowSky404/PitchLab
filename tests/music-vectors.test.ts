import { expect, test } from "bun:test";
import vectors from "../shared/test-vectors/music-v1.json";
import { cents, hzToMidi, midiToHz, nearest, note, transpose, tuningHz } from "../src/domain/music";

const tolerance = vectors.absoluteTolerance;

test("music v1: named notes and octave boundaries", () => {
  expect(vectors.version).toBe(1);
  expect(tuningHz).toBe(vectors.tuningHz);
  for (const { hz, midi, ...spelling } of vectors.notes) {
    const ref = note(midi);
    expect(ref).toMatchObject({ midi, ...spelling });
    expect(Math.abs(ref.frequency - hz)).toBeLessThanOrEqual(tolerance.hz);
    expect(Math.abs(hzToMidi(hz) - midi)).toBeLessThanOrEqual(tolerance.midi);
  }
});

test("music v1: continuous MIDI and nearest-note errors", () => {
  for (const row of vectors.nearest) {
    const result = nearest(row.hz);
    // Math.round(-0.5) returns -0, musically identical to MIDI 0.
    expect(result.midi === row.nearestMidi).toBe(true);
    expect(Math.abs(result.continuousMidi - row.midi)).toBeLessThanOrEqual(tolerance.midi);
    expect(Math.abs(midiToHz(row.midi) - row.hz)).toBeLessThanOrEqual(tolerance.hz);
    expect(Math.abs(result.errorCents - row.errorCents)).toBeLessThanOrEqual(tolerance.cents);
  }
});

test("music v1: target-relative cents and transposition", () => {
  for (const row of vectors.intervals) {
    const signed = cents(row.actualHz, row.targetHz);
    expect(Math.abs(signed - row.cents)).toBeLessThanOrEqual(tolerance.cents);
    const shifted = transpose(row.targetHz, row.cents);
    expect(Math.abs(shifted - row.actualHz)).toBeLessThanOrEqual(tolerance.hz);
  }
});

test("music v1: invalid frequencies, tuning and out-of-range notes", () => {
  for (const value of [...vectors.invalidHz, NaN, Infinity, -Infinity]) {
    expect(() => hzToMidi(value)).toThrow(RangeError);
    expect(() => nearest(value)).toThrow(RangeError);
    expect(() => nearest(440, value)).toThrow(RangeError);
    expect(() => note(69, value)).toThrow(RangeError);
    expect(() => cents(value, 440)).toThrow(RangeError);
    expect(() => cents(440, value)).toThrow(RangeError);
    expect(() => transpose(value, 0)).toThrow(RangeError);
  }
  for (const midi of vectors.invalidNoteMidi) expect(() => note(midi)).toThrow(RangeError);
  for (const hz of vectors.outsideNearestHz) expect(() => nearest(hz)).toThrow(RangeError);
});
