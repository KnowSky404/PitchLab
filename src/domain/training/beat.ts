import type { ToneEvent } from "../../audio/toneSchedule";
import { twoChoicePractice } from "./twoChoicePractice";
export { replayLimit } from "./twoChoicePractice";

export type Timing = "early" | "late";
export const bpm = 90;
const ms = (beats: number) => (beats * 60_000) / bpm;
export const finishMs = ms(5);
const onsets = [0, 1, 2, 3].map(ms);

function pulse(onsetMs: number): ToneEvent {
  return Object.freeze({
    waveform: "sine",
    frequencyHz: 440,
    onsetMs,
    durationMs: 60,
    attackMs: 12,
    releaseMs: 25,
    peakGain: 0.12,
  });
}
export function prompt(timing: Timing) {
  if (timing !== "early" && timing !== "late") throw RangeError("Invalid beat");
  const last = ms(timing === "early" ? 3.75 : 4.25);
  return Object.freeze([...onsets, last].map(pulse));
}

export function timingOf(events: readonly ToneEvent[]): Timing {
  if (events.length !== 5 || onsets.some((time, i) => events[i]?.onsetMs !== time))
    throw RangeError("Invalid beat grid");
  const last = events[4].onsetMs;
  if (last !== ms(3.75) && last !== ms(4.25)) throw RangeError("Invalid probe");
  return last < ms(4) ? "early" : "late";
}

export const { start, ended, playMore, answer } = twoChoicePractice(
  "beat",
  ["early", "late"],
  prompt,
);

export function feedback(r: ReturnType<typeof start>) {
  if (r.phase !== "feedback" && r.phase !== "done") return null;
  const timing = timingOf(r.prompts[r.index]);
  return { timing, correct: r.response === timing };
}
