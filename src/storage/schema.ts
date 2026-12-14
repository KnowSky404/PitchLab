import { z } from "zod";
import { cents } from "../domain/music";
import { difficulty, direction, protocol } from "../domain/training/protocol";
import { type Session, summarize } from "../domain/training/session";

const volume = z.int().min(1).max(100);
export const settingsSchema = z.strictObject({
  theme: z.enum(["system", "light", "dark"]),
  volume,
  difficulty,
  solfege: z.boolean(),
  target: z.int().min(60).max(100),
});
export type Settings = z.infer<typeof settingsSchema>;
export const defaults: Settings = {
  theme: "system",
  volume: 35,
  difficulty: 1200,
  solfege: true,
  target: 90,
};

const trial = z.strictObject({
  order: z.int().positive(),
  trialId: z.string(),
  firstHz: z.number().positive(),
  secondHz: z.number().positive(),
  signedCents: z.number(),
  response: z.enum(["higher", "lower"]).nullable(),
  correct: z.boolean().nullable(),
  responseTimeMs: z.number().nonnegative().nullable(),
  replayCount: z.int().nonnegative(),
  valid: z.boolean(),
  reason: z.enum(["pending", "cancelled", "abandoned", "audio"]).nullable(),
});
const conditions = z.looseObject({
  mode: z.enum(["practice", "assessment"]),
  difficulty,
  minHz: z.number().positive(),
  maxHz: z.number().positive(),
});
const record = z.object({
  schemaVersion: z.literal(1),
  appVersion: z.string().min(1),
  sessionId: z.string().min(1),
  module: z.literal("direction"),
  protocol: conditions,
  volume,
  gain: z.number(),
  volumeChange: z.strictObject({ to: volume, atMs: z.number().nonnegative() }).nullable(),
  startedAt: z.iso.datetime(),
  endedAt: z.iso.datetime().nullable(),
  durationMs: z.number().nonnegative(),
  status: z.enum(["completed", "abandoned", "invalid", "incomplete"]),
  trials: z.array(trial).max(20),
});
// Accept only a known protocol. Never trust stored derived totals.
export function parseSession(input: unknown): Session {
  const s = record.parse(input);
  const p = protocol(s.protocol.mode, s.protocol.difficulty, s.protocol);
  const invalid = () => {
    throw new Error("Invalid direction record");
  };
  if (
    Object.keys(s.protocol).length !== Object.keys(p).length ||
    Object.entries(p).some(([key, value]) => s.protocol[key] !== value) ||
    s.gain !== (p.peakGain * s.volume) / 100 ||
    s.trials.length > p.trialCount ||
    (s.volumeChange !== null && (s.status !== "abandoned" || s.volumeChange.atMs > s.durationMs)) ||
    (s.status === "incomplete") !== (s.endedAt === null)
  )
    invalid();
  for (const [i, t] of s.trials.entries()) {
    if (
      t.order !== i + 1 ||
      t.trialId !== `${s.sessionId}-${t.order}` ||
      Math.abs(t.signedCents) !== p.difficulty ||
      Math.abs(cents(t.secondHz, t.firstHz) - t.signedCents) > 1e-6 ||
      [t.firstHz, t.secondHz].some((f) => f < p.minHz || f > p.maxHz) ||
      (!p.replay && t.replayCount > 0) ||
      t.valid !== (t.reason === null) ||
      (!t.valid && t.response !== null) ||
      (t.response === null) !== (t.responseTimeMs === null) ||
      (!t.response && i < s.trials.length - 1) ||
      t.correct !== (t.response ? direction(t) === t.response : null)
    )
      invalid();
  }
  const summary = summarize(s.trials, p.trialCount);
  if (
    s.status === "completed" &&
    (summary.omissions ||
      s.trials.filter((t) => direction(t) === "higher").length !== p.trialCount / 2)
  )
    invalid();
  return { ...s, protocol: p, summary };
}

import { parseVocal, type Vocal } from "../domain/vocal/session";
export type TrainingRecord = Session | Vocal;
export function parseRecord(input: unknown): TrainingRecord {
  if (input && typeof input === "object" && "schemaVersion" in input) {
    if (input.schemaVersion === 1) return parseSession(input);
    if (input.schemaVersion === 2) return parseVocal(input);
  }
  throw Error("version");
}
