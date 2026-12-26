import type { ToneEvent } from "../../audio/toneSchedule";
import { differences, type Difference } from "./comparison";
import type { Answer } from "./protocol";

export const practiceLimit = 16;
type Position = Readonly<{ index: number; streak: boolean; blocks: number }>;
export function step(before: Position, hit: boolean, last: number): Position {
  const request = hit ? (before.streak ? -1 : 0) : 1;
  const next = before.index + request;
  const blocked = next < 0 || next > last;
  return {
    index: blocked ? before.index : next,
    streak: request === 0,
    blocks: before.blocks + Number(blocked),
  };
}

export type Practice = Position & Readonly<{ count: number; stop: null | "limit" | "boundary" }>;
export const initial: Practice = Object.freeze({
  index: differences.indexOf(100),
  streak: false,
  blocks: 0,
  count: 0,
  stop: null,
});
export function advance(before: Practice, hit: boolean): Practice {
  if (before.stop || before.count >= practiceLimit) throw Error("Practice finished");
  const position = step(before, hit, differences.length - 1);
  const count = before.count + 1;
  return {
    ...position,
    count,
    stop: position.blocks >= 3 ? "boundary" : count === practiceLimit ? "limit" : null,
  };
}
export function suggestion(state: Practice) {
  return state.stop === "limit" ? differences[state.index] : null;
}

type Pair = readonly [ToneEvent, ToneEvent];
export function stimulus(d: Difference, draw: () => number): Pair {
  if (!differences.includes(d)) throw RangeError("Unsupported gap");
  const sign = draw(),
    u = draw();
  if (![sign, u].every((n) => Number.isFinite(n) && n >= 0 && n < 1))
    throw RangeError("Invalid draw");
  const ratio = 2 ** (d / 1200);
  const low = 110 * (8 / ratio) ** u;
  const high = Math.min(880, low * ratio);
  const tone = (onsetMs: number, frequencyHz: number): ToneEvent =>
    Object.freeze({
      waveform: "sine",
      onsetMs,
      frequencyHz,
      durationMs: 400,
      attackMs: 12,
      releaseMs: 25,
      peakGain: 0.12,
    });
  return Object.freeze([tone(0, sign < 0.5 ? low : high), tone(600, sign < 0.5 ? high : low)]);
}

export function truth(pair: Pair): Answer {
  return pair[1].frequencyHz > pair[0].frequencyHz ? "higher" : "lower";
}
