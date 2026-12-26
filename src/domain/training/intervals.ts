import type { ToneEvent } from "../../audio/toneSchedule";
import { cents, midiToHz } from "../music";
import { balancedPractice, sample } from "./twoChoicePractice";
export { replayLimit } from "./twoChoicePractice";

export type SetSize = "two" | "three";
export const steps = Object.freeze({ third: 3, fourth: 5, fifth: 7 });
export type Interval = keyof typeof steps;
type Tone = ToneEvent & Readonly<{ midi: number }>;
type Pair = readonly [Tone, Tone];
const lowest = 48;
const span = 24;
const validStart = (midi: number) =>
  Number.isInteger(midi) && midi >= lowest && midi < lowest + span;

function tone(midi: number, onsetMs: number): Tone {
  return Object.freeze({
    midi,
    waveform: "sine",
    frequencyHz: midiToHz(midi, 440),
    onsetMs,
    durationMs: 400,
    attackMs: 12,
    releaseMs: 25,
    peakGain: 0.12,
  });
}

export function prompt(start: number, interval: Interval): Pair {
  if (!validStart(start) || !Object.hasOwn(steps, interval)) throw RangeError("Invalid interval");
  return Object.freeze([tone(start, 0), tone(start + steps[interval], 600)]);
}

function build(options: readonly [Interval, Interval] | readonly [Interval, Interval, Interval]) {
  const rules = balancedPractice("interval-identification", options, (interval, word) =>
    prompt(lowest + sample(span, word), interval),
  );
  type Block = ReturnType<typeof rules.start>;

  function identify(pair: Pair) {
    const [a, b] = pair;
    if (
      pair.length !== 2 ||
      !validStart(a.midi) ||
      !Number.isInteger(b.midi) ||
      a.frequencyHz !== midiToHz(a.midi, 440) ||
      b.frequencyHz !== midiToHz(b.midi, 440)
    )
      throw RangeError("Invalid interval notes");
    const gap = cents(b.frequencyHz, a.frequencyHz);
    const target = rules.choices.find(
      (key) => b.midi - a.midi === steps[key] && Math.abs(gap - steps[key] * 100) < 1e-9,
    );
    if (!target) throw RangeError("Unexpected signed interval");
    return target;
  }

  function feedback(block: Block) {
    if (block.phase !== "feedback" && block.phase !== "done") return null;
    const choice = block.response;
    if (block.choices !== rules.choices || !choice || !rules.choices.includes(choice))
      throw RangeError("Missing interval choice");
    const target = identify(block.prompts[block.index]);
    return { choice, target, correct: choice === target, semitones: steps[target] };
  }
  return Object.freeze({ ...rules, identify, feedback });
}

export const intervals = Object.freeze({
  two: build(["third", "fifth"]),
  three: build(["third", "fourth", "fifth"]),
});
