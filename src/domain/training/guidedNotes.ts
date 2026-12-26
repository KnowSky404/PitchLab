import type { ToneEvent } from "../../audio/toneSchedule";
import { midiToHz } from "../music";
import type { Mode } from "./protocol";

export const reference = 60;
export const noteSets = Object.freeze({
  two: Object.freeze([64, 67] as const),
  three: Object.freeze([62, 65, 69] as const),
});
export type NoteSet = keyof typeof noteSets;
export type Target = (typeof noteSets)[NoteSet][number];
export type Pitch = Target | typeof reference;
export const replayLimit = 2;
export const perNote = { practice: 4, assessment: 8 } as const;

type Tone<T extends Pitch> = ToneEvent & Readonly<{ midi: T }>;
type Pair = readonly [Tone<60>, Tone<Target>];
export type Round = Readonly<{
  protocolId: "guided-notes";
  version: 1;
  set: NoteSet;
  mode: Mode;
  volume: number;
  pairs: readonly Pair[];
  answers: readonly Target[];
  phase: "playing" | "ready" | "next" | "done";
  replays: number;
}>;

export function choices(set: NoteSet): readonly Target[] {
  if (set !== "two" && set !== "three") throw RangeError("Unknown set");
  return noteSets[set];
}
function tone<T extends Pitch>(midi: T, onsetMs: number): Tone<T> {
  return Object.freeze({
    midi,
    frequencyHz: midiToHz(midi, 440),
    waveform: "sine",
    onsetMs,
    durationMs: 400,
    attackMs: 12,
    releaseMs: 25,
    peakGain: 0.12,
  });
}
export function preview(set: NoteSet, midi: Pitch) {
  const notes = choices(set);
  if (midi !== reference && !notes.includes(midi)) throw RangeError("Unknown preview");
  return Object.freeze([tone(midi, 0)]);
}

// Reject the incomplete tail of the uint32 range before taking a remainder.
function index(n: number, draw: () => number) {
  const size = 2 ** 32;
  const limit = size - (size % n);
  for (let i = 0; i < 32; i++) {
    const word = draw();
    if (!Number.isInteger(word) || word < 0 || word >= size) throw RangeError("Expected uint32");
    if (word < limit) return word % n;
  }
  throw Error("Random source failed");
}
export function start(set: NoteSet, mode: Mode, volume: number, draw: () => number): Round {
  if (
    (mode !== "practice" && mode !== "assessment") ||
    !Number.isInteger(volume) ||
    volume < 1 ||
    volume > 100
  )
    throw RangeError("Invalid conditions");
  const pairs = choices(set).flatMap((midi) =>
    Array.from(
      { length: perNote[mode] },
      (): Pair => Object.freeze([tone(reference, 0), tone(midi, 600)]),
    ),
  );
  for (let i = pairs.length - 1; i > 0; i--) {
    const j = index(i + 1, draw);
    [pairs[i], pairs[j]] = [pairs[j], pairs[i]];
  }
  return Object.freeze({
    protocolId: "guided-notes",
    version: 1,
    set,
    mode,
    volume,
    pairs: Object.freeze(pairs),
    answers: Object.freeze([]),
    phase: "playing",
    replays: 0,
  });
}

export function ended(r: Round): Round {
  if (r.phase !== "playing") throw Error("Unexpected completion");
  return Object.freeze({ ...r, phase: "ready" });
}
export function playMore(r: Round): Round {
  if (r.phase === "next") return Object.freeze({ ...r, phase: "playing", replays: 0 });
  if (r.phase !== "ready" || r.mode !== "practice" || r.replays >= replayLimit)
    throw Error("Replay unavailable");
  return Object.freeze({ ...r, phase: "playing", replays: r.replays + 1 });
}
export function answer(r: Round, choice: Target): Round {
  if (r.phase !== "ready" || !choices(r.set).includes(choice)) throw Error("Invalid answer");
  const answers = Object.freeze([...r.answers, choice]);
  return Object.freeze({
    ...r,
    answers,
    phase: answers.length === r.pairs.length ? "done" : "next",
  });
}
export function feedback(r: Round) {
  if (r.phase !== "done" && (r.phase !== "next" || r.mode !== "practice")) return null;
  const i = r.answers.length - 1;
  return { target: r.pairs[i][1].midi, choice: r.answers[i] };
}
export function results(r: Round) {
  const notes = choices(r.set);
  if (
    r.phase !== "done" ||
    r.answers.length !== notes.length * perNote[r.mode] ||
    r.pairs.length !== r.answers.length
  )
    return null;
  const rows = notes.map((target) => {
    const replies = r.answers.filter((_, i) => r.pairs[i][1].midi === target);
    const correct = replies.filter((choice) => choice === target).length;
    return {
      target,
      correct,
      n: replies.length,
      errors: replies.length - correct,
      mistakes: notes
        .filter((note) => note !== target)
        .map((choice) => ({ choice, count: replies.filter((v) => v === choice).length })),
    };
  });
  if (
    rows.some(
      (row) =>
        row.n !== perNote[r.mode] || row.mistakes.reduce((n, m) => n + m.count, 0) !== row.errors,
    )
  )
    return null;
  const trials = r.answers.map((answer, i) => ({
    number: i + 1,
    target: r.pairs[i][1].midi,
    answer,
  }));
  return {
    rows,
    trials,
    correct: rows.reduce((n, row) => n + row.correct, 0),
    n: r.answers.length,
  };
}
