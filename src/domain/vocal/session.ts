import { z } from "zod";
import { detector } from "../../audio/yin";
import { glide, match, motions, rules, type Point } from "./score";
import { version } from "../../../package.json";

const hz = z.number().min(detector.minHz).max(detector.maxHz);
const ms = z.number().min(0).max(rules.responseMs);
const ratio = z.number().min(0).max(1);
export const policies = ["guided", "delayed", "unassisted"] as const;
const config = z.discriminatedUnion("kind", [
  z.strictObject({
    kind: z.literal("control"),
    motion: z.enum(motions),
    feedback: z.literal("guided"),
  }),
  z.strictObject({
    kind: z.literal("matching"),
    feedback: z.enum(policies),
    source: z.enum(["fixed", "anchor", "set", "random"]),
    minHz: hz,
    maxHz: hz,
    targets: z.array(hz).max(32),
    holdMs: z.literal([500, 1000, 2000]),
    tolerance: z.literal([10, 25, 50, 100]),
  }),
]);
export type Config = z.infer<typeof config>;
export function protocol(input: Config) {
  const c = config.parse(input);
  const assessment = c.feedback === "unassisted";
  if (
    c.kind === "matching" &&
    (c.maxHz < c.minHz ||
      c.targets.some((f) => f < c.minHz || f > c.maxHz) ||
      (c.source === "set"
        ? !c.targets.length
        : c.targets.length !== (c.source === "random" ? 0 : 1)))
  )
    throw Error("range");
  return {
    protocolId: "vocal-" + c.kind,
    protocolVersion: 1,
    mode: assessment ? ("assessment" as const) : ("practice" as const),
    feedback: c.feedback,
    trialCount: assessment ? 3 : 1,
    config: c,
    detector,
    rules,
    reference:
      c.kind === "matching"
        ? {
            waveform: "sine",
            durationMs: 820,
            gapMs: 0,
            peakGain: 0.16,
            attackMs: 12,
            releaseMs: 35,
            guardMs: 350,
            tuningHz: 440,
          }
        : null,
    replay: c.kind === "matching" && c.feedback === "guided" ? "restart-once" : "none",
  };
}
export function target(c: Config, random: () => number) {
  if (c.kind === "control") return null;
  if (c.source === "random") return Math.min(c.maxHz, c.minHz * (c.maxHz / c.minHz) ** random());
  return c.targets[Math.floor(random() * c.targets.length)];
}
const field = z.string().max(150);
export const conditions = z.strictObject({
  device: field,
  system: field,
  output: field,
  microphone: field,
  volume: field,
  noise: field,
  notes: field,
});
export type Conditions = z.infer<typeof conditions>;
const dsp = z.union([z.boolean(), z.enum(["all", "remote-only"])]).nullable();
const capture = z.strictObject({
  rateHz: z.int().positive(),
  sampleRate: z.int().positive().nullable(),
  channelCount: z.int().positive().nullable(),
  echoCancellation: dsp,
  noiseSuppression: dsp,
  autoGainControl: dsp,
});
export type Capture = z.infer<typeof capture>;
const signed = z.number().min(-5000).max(5000).nullable();
const abs = z.number().min(0).max(5000).nullable();
const core = {
  frames: z.int().min(0).max(126),
  validMs: ms,
  coverage: ratio,
  sdCents: abs,
  outcome: z.enum(["success", "failure", "unmeasurable"]),
};
const matching = z.strictObject({
  ...core,
  initialCents: signed,
  finalCents: signed,
  initialAbsCents: abs,
  finalAbsCents: abs,
  maeCents: abs,
  medianAbsCents: abs,
  rmseCents: abs,
  inTuneFraction: ratio.nullable(),
  longestMs: ms,
  entryMs: ms.nullable(),
  qualifiedMs: ms.nullable(),
  reductionCents: signed,
  correction: z.enum(["up", "down", "steady"]).nullable(),
  corrected: z.boolean(),
});
const control = z.strictObject({
  ...core,
  startHz: z.number().positive().nullable(),
  changeCents: signed,
  turnCents: signed,
  consistency: ratio.nullable(),
  directionCorrect: z.boolean().nullable(),
});
const trial = z.strictObject({
  trialId: z.string(),
  targetHz: hz.nullable(),
  replays: z.int().min(0).max(1),
  trace: z
    .array(z.tuple([ms, hz.nullable()]))
    .max(126)
    .nullable(),
  metrics: z.union([matching, control]),
});
export type VocalTrial = z.infer<typeof trial>;
export function measure(
  c: Config,
  id: string,
  f: number | null,
  points: Point[],
  keep: boolean,
  replays = 0,
): VocalTrial {
  return trial.parse({
    trialId: id,
    targetHz: f,
    replays,
    trace: keep ? points : null,
    metrics:
      c.kind === "control" ? glide(points, c.motion) : match(points, f!, c.tolerance, c.holdMs),
  });
}
const record = z.object({
  schemaVersion: z.literal(2),
  appVersion: z.string().min(1),
  sessionId: z.string().min(1),
  module: z.enum(["control", "matching"]),
  startedAt: z.iso.datetime(),
  endedAt: z.iso.datetime().nullable(),
  durationMs: z.number().nonnegative(),
  volume: z.int().min(1).max(100),
  conditions,
  capture,
  status: z.enum(["completed", "incomplete", "invalid", "abandoned"]),
  protocol: z.looseObject({ config }),
  trials: z.array(trial).max(3),
});
function canonical(v: unknown): unknown {
  if (Array.isArray(v)) return v.map(canonical);
  if (v && typeof v === "object")
    return Object.fromEntries(
      Object.entries(v)
        .sort(([a], [b]) => a.localeCompare(b))
        .map(([k, value]) => [k, canonical(value)]),
    );
  return v;
}
function equal(a: unknown, b: unknown) {
  return JSON.stringify(canonical(a)) === JSON.stringify(canonical(b));
}
export function parseVocal(input: unknown) {
  const s = record.parse(input),
    c = s.protocol.config,
    p = protocol(c);
  const invalid = () => {
    throw Error("Invalid vocal record");
  };
  if (
    !equal(p, s.protocol) ||
    s.module !== c.kind ||
    (s.status === "incomplete") !== (s.endedAt === null) ||
    (s.status === "completed"
      ? s.trials.length !== p.trialCount
      : s.trials.length >= p.trialCount) ||
    s.durationMs < s.trials.length * rules.responseMs
  )
    invalid();
  for (const [i, t] of s.trials.entries()) {
    const m = t.metrics,
      f = t.targetHz;
    if (
      t.trialId !== s.sessionId + "-" + (i + 1) ||
      (p.replay === "none" && t.replays) ||
      m.coverage !== m.validMs / rules.responseMs ||
      (m.frames === 0) !== (m.validMs === 0) ||
      (m.sdCents === null) !== !m.frames ||
      (m.coverage < rules.minCoverage && m.outcome !== "unmeasurable")
    )
      invalid();
    if (c.kind === "matching") {
      if (
        f === null ||
        f < c.minHz ||
        f > c.maxHz ||
        (c.targets.length && !c.targets.includes(f)) ||
        !("maeCents" in m)
      )
        throw Error("target");
      if (
        (m.maeCents === null) !== !m.frames ||
        m.initialAbsCents !== (m.initialCents === null ? null : Math.abs(m.initialCents)) ||
        m.finalAbsCents !== (m.finalCents === null ? null : Math.abs(m.finalCents)) ||
        (m.qualifiedMs !== null) !== m.longestMs >= c.holdMs ||
        m.longestMs > m.validMs ||
        m.outcome !==
          (m.coverage < rules.minCoverage
            ? "unmeasurable"
            : m.qualifiedMs !== null
              ? "success"
              : "failure") ||
        (m.corrected && m.outcome !== "success")
      )
        invalid();
    } else if (
      f !== null ||
      !("directionCorrect" in m) ||
      m.outcome !==
        (m.directionCorrect === null
          ? "unmeasurable"
          : m.directionCorrect && (m.consistency ?? 0) >= rules.consistency
            ? "success"
            : "failure")
    )
      invalid();
    if (t.trace) {
      if (
        t.trace.some(([at], j, all) => at >= rules.responseMs || (j > 0 && at <= all[j - 1][0])) ||
        !equal(t, measure(c, t.trialId, f, t.trace, true, t.replays))
      )
        invalid();
    }
  }
  const count = (outcome: string) => s.trials.filter((t) => t.metrics.outcome === outcome).length;
  const successful = count("success"),
    unsuccessful = count("failure"),
    measurable = successful + unsuccessful;
  return {
    ...s,
    protocol: p,
    summary: {
      completed: s.trials.length,
      successful,
      unsuccessful,
      measurable,
      unmeasurable: count("unmeasurable"),
      invalid: Number(s.status === "invalid"),
      abandoned: Number(s.status === "abandoned"),
      missing: p.trialCount - s.trials.length,
      successRate: measurable ? successful / measurable : null,
      corrections: s.trials.filter((t) => "corrected" in t.metrics && t.metrics.corrected).length,
    },
  };
}
export type Vocal = ReturnType<typeof parseVocal>;
export function begin(
  c: Config,
  sessionId: string,
  startedAt: string,
  volume: number,
  conditions: Conditions,
  capture: Capture,
) {
  return parseVocal({
    schemaVersion: 2,
    appVersion: version,
    sessionId,
    module: c.kind,
    protocol: protocol(c),
    startedAt,
    endedAt: null,
    volume,
    conditions,
    capture,
    durationMs: 0,
    status: "incomplete",
    trials: [],
  });
}
