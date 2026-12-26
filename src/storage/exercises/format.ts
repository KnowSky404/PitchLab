import { z } from "zod";
import { prepareTones } from "../../audio/toneSchedule";

export const exerciseLimits = Object.freeze({
  attempts: 256,
  trials: 128,
  events: 32,
  attemptBytes: 65536,
  backupBytes: 2097152,
});

const utc = z.iso.datetime({ precision: 3 }).refine((s) => new Date(s).toISOString() === s);
const id = z.uuidv4().regex(/^[a-f0-9-]+$/);
const protocolId = z.string().regex(/^[a-z][a-z0-9-]{0,39}$/);
const protocolVersion = z.int().min(1).max(65535);
// Preserve legacy zero padding verbatim. New channels use canonical SemVer numbers.
const legacyVersion = /^\d{1,4}\.\d{1,4}\.\d{1,4}(?:-dev\.\d{1,4})?$/;
const prereleaseVersion =
  /^(?:(?:0|[1-9]\d{0,3})\.){2}(?:0|[1-9]\d{0,3})-(?:alpha|beta|rc)\.(?:0|[1-9]\d{0,3})$/;
const appVersion = z
  .string()
  .max(40)
  .refine((value) => legacyVersion.test(value) || prereleaseVersion.test(value));
const day = 86400000;
const event = z
  .strictObject({
    waveform: z.literal("sine"),
    onsetMs: z.number(),
    durationMs: z.number(),
    attackMs: z.number(),
    releaseMs: z.number(),
    frequencyHz: z.number(),
    peakGain: z.number(),
  })
  .readonly();

const trial = z
  .strictObject({
    order: z.int().min(1).max(exerciseLimits.trials),
    events: z.array(event).min(1).max(exerciseLimits.events).readonly(),
    response: z.int().nonnegative(),
    responseMs: z.number().nonnegative().max(day),
    replays: z.int().min(0).max(32),
    valid: z.literal(true),
    reason: z.null(),
  })
  .readonly();

const attempt = z
  .strictObject({
    schemaVersion: z.literal(1),
    attemptId: id,
    appVersion,
    protocolId,
    protocolVersion,
    mode: z.enum(["practice", "assessment"]),
    status: z.literal("completed"),
    startedAt: utc,
    endedAt: utc,
    durationMs: z.number().positive().max(day),
    conditions: z
      .strictObject({
        tuningHz: z.literal(440),
        volume: z.int().min(1).max(100),
        sampleRateHz: z.int().min(8000).max(192000),
        alternatives: z.int().min(2).max(32),
        guess: z.literal("uniform"),
      })
      .readonly(),
    plannedTrials: z.int().min(1).max(exerciseLimits.trials),
    trials: z.array(trial).min(1).max(exerciseLimits.trials).readonly(),
  })
  .readonly();

export type Attempt = z.infer<typeof attempt>;

// Only application code can register a reviewed protocol. The file cannot supply
// an answer key, scoring logic or an extensible bag of conditions.
export type ExerciseContract = {
  protocolId: string;
  protocolVersion: number;
  // Reject any unsupported condition or stimulus. Derive one option per trial.
  answers: (record: Attempt) => readonly number[];
};

export function validator(contracts: readonly ExerciseContract[]) {
  const registry = new Map<string, ExerciseContract["answers"]>();
  for (const contract of contracts) {
    const key = `${protocolId.parse(contract.protocolId)}:${protocolVersion.parse(contract.protocolVersion)}`;
    if (registry.has(key)) throw Error("duplicate protocol");
    registry.set(key, contract.answers);
  }
  return (input: unknown) => {
    // Bound direct in-memory saves before visiting arrays with the schema.
    const candidate = input as Attempt;
    if (
      !Array.isArray(candidate?.trials) ||
      candidate.trials.length > exerciseLimits.trials ||
      candidate.trials.some(
        (t) => !Array.isArray(t?.events) || t.events.length > exerciseLimits.events,
      )
    )
      throw Error("invalid trials");
    const result = attempt.safeParse(input);
    if (!result.success) throw Error("invalid attempt");
    const row = result.data;
    const answers = registry.get(`${row.protocolId}:${row.protocolVersion}`);
    if (!answers) throw Error("unsupported protocol");
    if (row.trials.length !== row.plannedTrials || row.endedAt < row.startedAt)
      throw Error("invalid completion");
    const { volume, sampleRateHz, alternatives } = row.conditions;
    let elapsed = 0;
    for (const [index, t] of row.trials.entries()) {
      if (
        t.order !== index + 1 ||
        t.response >= alternatives ||
        (row.mode === "assessment" && t.replays)
      )
        throw Error("invalid response");
      const plan = prepareTones(t.events, volume);
      plan.scheduleAt(0, sampleRateHz);
      elapsed += plan.durationMs * (1 + t.replays) + t.responseMs;
    }
    if (elapsed > row.durationMs) throw Error("invalid duration");
    const key = answers(row);
    if (key.length !== row.plannedTrials) throw Error("invalid protocol");
    let correct = 0;
    for (const [i, t] of row.trials.entries()) {
      const answer = key[i];
      if (!Number.isInteger(answer) || answer < 0 || answer >= alternatives)
        throw Error("invalid answer");
      if (answer === t.response) correct++;
    }
    const text = JSON.stringify(row);
    // The accepted fields are all ASCII, so length is the exact UTF-8 byte count.
    if (text.length > exerciseLimits.attemptBytes) throw Error("attempt too large");
    return {
      row,
      text,
      summary: Object.freeze({ correct, total: key.length, uniformChance: 1 / alternatives }),
    };
  };
}

const envelope = z.strictObject({
  format: z.literal("pitchlab-exercises"),
  version: z.literal(1),
  exportedAt: utc,
  attempts: z.array(z.unknown()).max(exerciseLimits.attempts),
});

// V1 exports contain only compact ASCII JSON, with no escapes or free text.
// Bound container sizes and depth before JSON.parse materializes untrusted arrays.
// JSON.parse and the schemas below remain responsible for syntax and types.
export function parseWire(text: string, single: boolean) {
  const limit = single ? exerciseLimits.attemptBytes : exerciseLimits.backupBytes;
  if (typeof text !== "string" || !text.length || text.length > limit) throw Error("invalid size");
  const stack: number[] = [];
  const arrays = single
    ? [exerciseLimits.trials, exerciseLimits.events]
    : [exerciseLimits.attempts, exerciseLimits.trials, exerciseLimits.events];
  const rowDepth = single ? 0 : 2;
  let rowStart = 0;
  let stringStart = -1;
  for (let i = 0; i < text.length; i++) {
    const c = text[i];
    if (c === '"') stringStart = stringStart < 0 ? i : -1;
    else if (stringStart >= 0) {
      if (i - stringStart > 40 || !/[A-Za-z0-9.:-]/.test(c)) throw Error("invalid text");
    } else if (c === "{" || c === "[") {
      if (stack.length === rowDepth) rowStart = i;
      // An array belongs to the enclosing object. Each row, trial and event
      // adds two levels (the array and the object within it).
      const size = c === "{" ? 16 : arrays[(stack.length - 1) / 2];
      if (!size || stack.length >= 7) throw Error("invalid depth");
      stack.push(size);
    } else if (c === "}" || c === "]") {
      stack.pop();
      if (stack.length === rowDepth && i - rowStart + 1 > exerciseLimits.attemptBytes)
        throw Error("attempt too large");
    } else if (c === "," && --stack[stack.length - 1] <= 0) throw Error("too many fields");
  }
  let value: unknown;
  try {
    value = JSON.parse(text);
  } catch {
    // A parser error may quote private input.
    throw Error("invalid JSON");
  }
  if (JSON.stringify(value) !== text) throw Error("noncanonical JSON");
  return value;
}

export async function readBackup(file: Blob) {
  if (file.size > exerciseLimits.backupBytes) throw Error("backup too large");
  const bytes = await file.arrayBuffer();
  const text = new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes);
  const parsed = envelope.safeParse(parseWire(text, false));
  if (!parsed.success) throw Error("invalid backup");
  return parsed.data.attempts;
}

export function backup(rows: readonly Attempt[]) {
  const text = JSON.stringify({
    format: "pitchlab-exercises",
    version: 1,
    exportedAt: new Date().toISOString(),
    attempts: rows,
  });
  if (rows.length > exerciseLimits.attempts || text.length > exerciseLimits.backupBytes)
    throw Error("exercise capacity");
  return text;
}
