import type { Attempt, ExerciseContract } from "../../src/storage/exercises/format";
import { exerciseStore } from "../../src/storage/exercises/store";

// Synthetic storage contract only. No production protocol or playback.
const pulse = {
  waveform: "sine" as const,
  onsetMs: 0,
  durationMs: 60,
  attackMs: 12,
  releaseMs: 25,
  frequencyHz: 440,
  peakGain: 0.08,
};
const events = [[pulse], [pulse, { ...pulse, onsetMs: 200 }]];
export const fixtureContract: ExerciseContract = {
  protocolId: "fixture-pulses",
  protocolVersion: 1,
  answers(record) {
    if (record.conditions.alternatives !== 2 || record.trials.length !== 2)
      throw Error("invalid fixture");
    const key = record.trials.map((t) => {
      const index = events.findIndex((list) => JSON.stringify(list) === JSON.stringify(t.events));
      if (index < 0) throw Error("invalid pulse");
      return index;
    });
    if (key[0] === key[1]) throw Error("unbalanced fixture");
    return key;
  },
};
export function fixtureAttempt(n: number) {
  return {
    schemaVersion: 1,
    attemptId: `00000000-0000-4000-8000-${n.toString(16).padStart(12, "0")}`,
    appVersion: "0.0.0-dev.1",
    protocolId: fixtureContract.protocolId,
    protocolVersion: fixtureContract.protocolVersion,
    mode: "practice",
    status: "completed",
    startedAt: "2026-01-01T00:00:00.000Z",
    endedAt: "2026-01-01T00:00:03.000Z",
    durationMs: 3000,
    conditions: {
      tuningHz: 440,
      volume: 35,
      sampleRateHz: 48000,
      alternatives: 2,
      guess: "uniform",
    },
    plannedTrials: 2,
    trials: events.map((list, i) => ({
      order: i + 1,
      events: list.map((t) => ({ ...t })),
      response: 0,
      responseMs: 230.25,
      replays: 0,
      valid: true as const,
      reason: null,
    })),
  } satisfies Attempt;
}

export function fixtureStore() {
  return exerciseStore([fixtureContract]);
}
