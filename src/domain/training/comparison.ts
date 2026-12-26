import type { ToneEvent } from "../../audio/toneSchedule";
import { wilson } from "./evidence";
import type { Mode } from "./protocol";

export const differences = [10, 25, 50, 100, 200, 400] as const;
export type Difference = (typeof differences)[number];
export type Task = Difference | "gain";
export type Choice = 0 | 1;
type Pair = readonly [ToneEvent, ToneEvent];
type Draw = () => number;
const size = 2 ** 32;
function word(draw: Draw) {
  const value = draw();
  if (!Number.isInteger(value) || value < 0 || value >= size)
    throw RangeError("Invalid random draw");
  return value;
}
function index(n: number, draw: Draw) {
  const limit = size - (size % n);
  for (let attempt = 0; attempt < 32; attempt++) {
    const x = word(draw);
    if (x < limit) return x % n;
  }
  throw Error("Random source failed");
}

function pair(a: number, b: number, x: number, y: number): Pair {
  const tone = (onsetMs: number, frequencyHz: number, peakGain: number): ToneEvent =>
    Object.freeze({
      waveform: "sine",
      onsetMs,
      frequencyHz,
      peakGain,
      durationMs: 400,
      attackMs: 12,
      releaseMs: 25,
    });
  return Object.freeze([tone(0, a, x), tone(600, b, y)]);
}

export function demo(d: 700 | 1200 | "gain") {
  return d === "gain" ? pair(440, 440, 0.08, 0.16) : pair(220, 220 * 2 ** (d / 1200), 0.12, 0.12);
}

export function key(task: Task, [a, b]: Pair): Choice {
  // Fixed positive master scaling preserves the ordering of these two peaks.
  return task === "gain"
    ? a.peakGain > b.peakGain
      ? 0
      : 1
    : a.frequencyHz < b.frequencyHz
      ? 0
      : 1;
}

export function order([a, b]: Pair) {
  return a.peakGain === b.peakGain ? "equal" : a.peakGain < b.peakGain ? "rise" : "fall";
}

export function block(task: Task, mode: Mode, draw: Draw) {
  if (task !== "gain" && !differences.includes(task)) throw RangeError("Unsupported difference");
  if (mode !== "practice" && mode !== "assessment") throw RangeError("Unsupported mode");
  const count = mode === "practice" ? 1 : 2;
  const pairs: Pair[] = [];
  const low = 0.08,
    high = 0.16;
  for (let i = 0; i < count; i++) {
    if (task === "gain") {
      for (let j = 0; j < 6; j++) pairs.push(pair(440, 440, low, high), pair(440, 440, high, low));
      continue;
    }
    const r = 2 ** (task / 1200);
    for (const up of [false, true]) {
      for (const [x, y] of [
        [low, low],
        [high, high],
        [low, high],
        [high, low],
        [low, high],
        [high, low],
      ]) {
        const a = 110 * (8 / r) ** (word(draw) / size);
        const b = Math.min(880, a * r);
        pairs.push(up ? pair(a, b, x, y) : pair(b, a, x, y));
      }
    }
  }
  for (let i = pairs.length - 1; i > 0; i--) {
    const j = index(i + 1, draw);
    [pairs[i], pairs[j]] = [pairs[j], pairs[i]];
  }
  return Object.freeze(pairs);
}

type Response = { number: number; choice: Choice; ms: number; replays: number };
export type Round = Readonly<{
  mode: Mode;
  task: Task;
  volume: number;
  pairs: readonly Pair[];
  answers: readonly Response[];
  phase: "playing" | "answer" | "next" | "done";
  readyAt: number;
  replays: number;
}>;
export function start(task: Task, mode: Mode, volume: number, draw: Draw): Round {
  if (!Number.isInteger(volume) || volume < 1 || volume > 100) throw RangeError("Invalid volume");
  return {
    task,
    mode,
    volume,
    pairs: block(task, mode, draw),
    answers: [],
    phase: "playing",
    readyAt: 0,
    replays: 0,
  };
}

export function playMore(round: Round): Round {
  if (round.phase === "next") return { ...round, phase: "playing", replays: 0 };
  if (round.phase === "answer" && round.mode === "practice" && round.replays < 32)
    return { ...round, phase: "playing", replays: round.replays + 1 };
  throw Error("Playback unavailable");
}

export function ended(round: Round, now: number): Round {
  if (round.phase !== "playing" || !Number.isFinite(now) || now < round.readyAt)
    throw Error("Invalid completion");
  return { ...round, phase: "answer", readyAt: now };
}

export function answer(round: Round, choice: Choice, now: number): Round {
  const ms = now - round.readyAt;
  if (round.phase !== "answer" || !Number.isFinite(ms) || ms < 0 || (choice !== 0 && choice !== 1))
    throw Error("Invalid answer");
  const answers = [
    ...round.answers,
    { number: round.answers.length + 1, choice, ms, replays: round.replays },
  ];
  return {
    ...round,
    answers,
    phase: answers.length === round.pairs.length ? "done" : "next",
    readyAt: now,
  };
}

export function results({ phase, pairs, task, answers }: Round) {
  if (phase !== "done" || pairs.length !== answers.length) return null;
  const rows = pairs.map((tones, i) => ({
    key: key(task, tones),
    order: order(tones),
    correct: key(task, tones) === answers[i].choice,
  }));
  function stats(group: typeof rows) {
    const n = group.length,
      correct = group.filter((row) => row.correct).length;
    const interval = wilson(correct, n);
    if (!interval) throw Error("Empty result");
    return { correct, n, interval };
  }
  const choices = [0, 1] as const;
  const orders = ["equal", "rise", "fall"] as const;
  const unequal = rows.filter((row) => row.order !== "equal");
  return {
    total: stats(rows),
    byAnswer: choices.map((choice) => stats(rows.filter((row) => row.key === choice))),
    pitch:
      task === "gain"
        ? null
        : {
            cells: orders.map((order) => {
              const group = rows.filter((row) => row.order === order);
              return {
                order,
                all: stats(group),
                byAnswer: choices.map((choice) => stats(group.filter((row) => row.key === choice))),
              };
            }),
            unequal: stats(unequal),
            aligned: [true, false].map((same) =>
              stats(unequal.filter((row) => ((row.order === "rise") === (row.key === 0)) === same)),
            ),
          },
  };
}
