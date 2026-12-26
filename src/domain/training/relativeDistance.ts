import type { ToneEvent } from "../../audio/toneSchedule";
import { midiToHz } from "../music";

export const starts = Object.freeze([60, 63, 67, 70] as const);
export type Start = (typeof starts)[number];
export type Position = "first" | "second";
export const practiceLength = 8;
export const replayLimit = 2;

type Tone = ToneEvent & Readonly<{ midi: Start }>;
type Prompt = readonly [Tone, Tone, Tone, Tone];
export type Practice = Readonly<{
  protocolId: "relative-distance";
  version: 1;
  volume: number;
  prompts: readonly Prompt[];
  index: number;
  replays: number;
  phase: "playing" | "ready" | "feedback" | "done";
  response?: Position;
}>;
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
function sample(count: number, word: () => number) {
  const range = 2 ** 32;
  for (let attempt = 0; attempt < 32; attempt++) {
    const x = word();
    if (!Number.isInteger(x) || x < 0 || x >= range) throw RangeError("Expected uint32");
    if (x < range - (range % count)) return x % count;
  }
  throw Error("Random source unavailable");
}
export function start(volume: number, word: () => number): Practice {
  if (!Number.isInteger(volume) || volume < 1 || volume > 100) throw RangeError("Invalid volume");
  const prompts = Array.from({ length: practiceLength }, (_, i) =>
    prompt(starts[sample(4, word)], starts[sample(4, word)], i < 4 ? "first" : "second"),
  );
  for (let i = prompts.length - 1; i > 0; i--) {
    const j = sample(i + 1, word);
    [prompts[i], prompts[j]] = [prompts[j], prompts[i]];
  }
  return Object.freeze({
    protocolId: "relative-distance",
    version: 1,
    volume,
    prompts: Object.freeze(prompts),
    index: 0,
    replays: 0,
    phase: "playing",
  });
}
export function ended(r: Practice): Practice {
  if (r.phase !== "playing") throw Error("Unexpected end");
  return Object.freeze({ ...r, phase: "ready" });
}
export function playMore(r: Practice): Practice {
  if (r.phase === "feedback" && r.index < practiceLength - 1)
    return Object.freeze({
      ...r,
      index: r.index + 1,
      replays: 0,
      phase: "playing",
      response: undefined,
    });
  if (r.phase !== "ready" || r.replays >= replayLimit) throw Error("No replay");
  return Object.freeze({ ...r, replays: r.replays + 1, phase: "playing" });
}
export function answer(r: Practice, response: Position): Practice {
  if (r.phase !== "ready" || (response !== "first" && response !== "second"))
    throw Error("Invalid response");
  return Object.freeze({
    ...r,
    response,
    phase: r.index === practiceLength - 1 ? "done" : "feedback",
  });
}
export function feedback(r: Practice) {
  if (r.phase !== "feedback" && r.phase !== "done") return null;
  const gaps = distances(r.prompts[r.index]);
  return { ...gaps, correct: r.response === gaps.larger };
}
