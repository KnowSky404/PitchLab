import type { ToneEvent } from "../../audio/toneSchedule";
import { midiToHz } from "../music";
import { sample, twoChoicePractice } from "./twoChoicePractice";
export { practiceLength, replayLimit } from "./twoChoicePractice";

export const starts = Object.freeze([60, 63, 67, 70] as const);
export type Start = (typeof starts)[number];
export type Position = "first" | "second";

type Tone = ToneEvent & Readonly<{ midi: Start }>;
type Prompt = readonly [Tone, Tone, Tone, Tone];
const small = [63, 60, 70, 67] as const;
const large = [67, 70, 60, 63] as const;
function tone(midi: Start, onsetMs: number): Tone {
  return Object.freeze({
    waveform: "sine",
    midi,
    frequencyHz: midiToHz(midi, 440),
    onsetMs,
    durationMs: 400,
    attackMs: 12,
    releaseMs: 25,
    peakGain: 0.12,
  });
}
export function prompt(a: Start, b: Start, larger: Position): Prompt {
  const i = starts.indexOf(a),
    j = starts.indexOf(b);
  if (i < 0 || j < 0 || (larger !== "first" && larger !== "second"))
    throw RangeError("Unknown distance prompt");
  const first = larger === "first" ? large[i] : small[i];
  const second = larger === "second" ? large[j] : small[j];
  return Object.freeze([tone(a, 0), tone(first, 600), tone(b, 1600), tone(second, 2200)]);
}

function distance(a: Tone, b: Tone) {
  for (const t of [a, b])
    if (!starts.includes(t.midi) || t.frequencyHz !== midiToHz(t.midi, 440))
      throw RangeError("Invalid pitch");
  const gap = Math.abs(b.midi - a.midi) * 100;
  const cents = Math.abs(1200 * Math.log2(b.frequencyHz / a.frequencyHz));
  if ((gap !== 300 && gap !== 700) || Math.abs(cents - gap) > 1e-9)
    throw RangeError("Invalid ratio");
  return gap;
}
export function distances([a, b, c, d]: Prompt) {
  const first = distance(a, b),
    second = distance(c, d);
  if (first === second) throw RangeError("Expected unequal distances");
  return { first, second, larger: first > second ? ("first" as const) : ("second" as const) };
}
export const { start, ended, playMore, answer } = twoChoicePractice(
  "relative-distance",
  ["first", "second"],
  (larger, word) => prompt(starts[sample(4, word)], starts[sample(4, word)], larger),
);
export type Practice = ReturnType<typeof start>;
export function feedback(r: Practice) {
  if (r.phase !== "feedback" && r.phase !== "done") return null;
  const gaps = distances(r.prompts[r.index]);
  return { ...gaps, correct: r.response === gaps.larger };
}
