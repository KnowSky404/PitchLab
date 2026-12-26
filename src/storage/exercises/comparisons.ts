import { version } from "../../../package.json";
import { differences, key, type Round, type Task } from "../../domain/training/comparison";
import { validator, type Attempt, type ExerciseContract } from "./format";
import { exerciseStore } from "./store";

const pitch = "pitch-direction-roving";
const gain = "digital-gain-order";
const grid = 2 ** 32;
function near(a: number, b: number) {
  // Allow only cross-engine rounding in exp/log arithmetic, far below a grid step.
  return Math.abs(a - b) <= 16 * Number.EPSILON * b;
}

function infer(row: Attempt): Task {
  if (row.protocolId === gain) return "gain";
  if (row.trials[0].events.length !== 2) throw Error("Expected two tones");
  const [a, b] = row.trials[0].events;
  const d = differences.find((d) =>
    near(
      Math.max(a.frequencyHz, b.frequencyHz),
      Math.min(a.frequencyHz, b.frequencyHz) * 2 ** (d / 1200),
    ),
  );
  if (!d) throw Error("Unsupported pitch difference");
  return d;
}

function answers(row: Attempt) {
  const repeats = row.mode === "practice" ? 1 : 2;
  if (row.conditions.alternatives !== 2 || row.plannedTrials !== 12 * repeats)
    throw Error("Invalid comparison size");
  const task = infer(row);
  // Slots within each sign are LL, LH, HL, HH. Gain-order uses just the two unequal pairs.
  const counts = task === "gain" ? [0, 6, 6, 0] : [1, 2, 2, 1, 1, 2, 2, 1];
  const expected = counts.map((n) => n * repeats);
  const truth = row.trials.map(({ events }) => {
    if (
      events.length !== 2 ||
      events.some(
        (e, i) =>
          e.onsetMs !== 600 * i ||
          e.durationMs !== 400 ||
          e.attackMs !== 12 ||
          e.releaseMs !== 25 ||
          ![0.08, 0.16].includes(e.peakGain),
      )
    )
      throw Error("Invalid comparison pair");
    const [a, b] = events;
    if (task === "gain") {
      if (a.frequencyHz !== 440 || b.frequencyHz !== 440) throw Error("Expected A4");
    } else {
      const r = 2 ** (task / 1200);
      const lower = Math.min(a.frequencyHz, b.frequencyHz);
      const u = Math.round((Math.log(lower / 110) / Math.log(8 / r)) * grid);
      if (
        u < 0 ||
        u >= grid ||
        !near(lower, 110 * (8 / r) ** (u / grid)) ||
        !near(Math.max(a.frequencyHz, b.frequencyHz), lower * r)
      )
        throw Error("Invalid frequency grid");
    }
    const choice = key(task, [a, b]);
    const slot =
      (task === "gain" ? 0 : 4 * choice) +
      (a.peakGain === 0.16 ? 2 : 0) +
      (b.peakGain === 0.16 ? 1 : 0);
    if (--expected[slot] < 0) throw Error("Unbalanced block");
    return choice;
  });
  if (expected.some((n) => n !== 0)) throw Error("Incomplete block");
  return truth;
}
const contracts: ExerciseContract[] = [pitch, gain].map((protocolId) => ({
  protocolId,
  protocolVersion: 1,
  answers,
}));
export const validateComparison = validator(contracts);
export const comparisonStore = exerciseStore(contracts);
export type ComparisonReview = Awaited<ReturnType<typeof comparisonStore.review>>;

// Reading never trusts an imported key, difficulty or summary.
export function comparisonTask(row: Attempt) {
  return infer(row);
}

export function completedComparison(
  round: Round,
  timing: {
    attemptId: string;
    startedAt: string;
    endedAt: string;
    startMs: number;
    sampleRateHz: number;
  },
) {
  if (round.phase !== "done" || round.answers.length !== round.pairs.length)
    throw Error("Incomplete comparison");
  const { row } = validateComparison({
    schemaVersion: 1,
    appVersion: version,
    attemptId: timing.attemptId,
    protocolId: round.task === "gain" ? gain : pitch,
    protocolVersion: 1,
    mode: round.mode,
    status: "completed",
    startedAt: timing.startedAt,
    endedAt: timing.endedAt,
    durationMs: round.readyAt - timing.startMs,
    conditions: {
      tuningHz: 440,
      volume: round.volume,
      sampleRateHz: timing.sampleRateHz,
      alternatives: 2,
      guess: "uniform",
    },
    plannedTrials: round.pairs.length,
    trials: round.answers.map((a, i) => ({
      order: a.number,
      events: round.pairs[i],
      response: a.choice,
      responseMs: a.ms,
      replays: a.replays,
      valid: true,
      reason: null,
    })),
  });
  if (infer(row) !== round.task) throw Error("Inconsistent task");
  return row;
}
