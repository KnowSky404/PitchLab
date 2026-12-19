import { z } from "zod";
import { difficulty } from "../domain/training/protocol";
import { parseSession, type TrainingRecord } from "./schema";

export const exchangeFile = "pitchlab-direction.json";
const format = "pitchlab-direction";
const apple = z.strictObject({
  completedAt: z.int().min(946684800000).lt(4102444800000),
  correct: z.int().nonnegative(),
  id: z.string().regex(/^[A-F0-9]{8}-(?:[A-F0-9]{4}-){3}[A-F0-9]{12}$/),
  level: difficulty,
  mode: z.enum(["practice", "assessment"]),
  version: z.literal(1),
});
const envelope = z.strictObject({
  entries: z
    .array(z.strictObject({ kind: z.enum(["apple-summary", "web-trials"]), source: z.string() }))
    .max(5000),
  format: z.literal(format),
  version: z.literal(1),
});

export function identity(id: string) {
  if (/^[a-f0-9]{32}$/i.test(id))
    return id.replace(/^(.{8})(.{4})(.{4})(.{4})(.{12})$/, "$1-$2-$3-$4-$5").toUpperCase();
  return /^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(id) ? id.toUpperCase() : id;
}

function invalid(): never {
  throw Error("invalid");
}

function webRow(input: unknown) {
  const s = parseSession(input);
  const identifier = /^[a-zA-Z0-9._-]{1,128}$/;
  const timestamp = /^20\d\d-\d\d-\d\dT\d\d:\d\d:\d\d\.\d{3}Z$/;
  if (
    s.status !== "completed" ||
    !s.endedAt ||
    ![s.sessionId, s.appVersion].every((v) => identifier.test(v)) ||
    ![s.startedAt, s.endedAt].every((v) => timestamp.test(v)) ||
    !Number.isFinite(s.summary.meanMs) ||
    !Number.isFinite(s.summary.medianMs)
  )
    invalid();
  return {
    kind: "web-trials" as const,
    source: JSON.stringify(s),
    id: identity(s.sessionId),
    completedAt: Date.parse(s.endedAt),
    mode: s.protocol.mode,
    level: s.protocol.difficulty,
    correct: s.summary.correct,
    total: s.protocol.trialCount,
  };
}

function unpack({ kind, source }: z.infer<typeof envelope>["entries"][number]) {
  const value: unknown = JSON.parse(source);
  if (kind === "web-trials") {
    const row = webRow(value);
    if (row.source !== source) invalid();
    return row;
  }
  const score = apple.parse(value);
  const total = score.mode === "practice" ? 10 : 20;
  if (score.correct > total || JSON.stringify(score) !== source) invalid();
  return { ...score, kind, source, total };
}

export type ExchangeRow = ReturnType<typeof unpack>;

function check(rows: ExchangeRow[]) {
  if (rows.length > 5000) throw Error("size");
  if (new Set(rows.map((r) => r.id)).size !== rows.length) invalid();
}

export function mergeExchange(existing: ExchangeRow[], incoming: ExchangeRow[]) {
  check(existing);
  check(incoming);
  const before = new Map(existing.map((row) => [row.id, row]));
  const rows = [...existing];
  for (const row of incoming) {
    const prior = before.get(row.id);
    if (!prior) rows.push(row);
    else if (prior.kind !== row.kind || prior.source !== row.source) throw Error("conflict");
  }
  check(rows);
  return rows;
}

export function encodeExchange(rows: ExchangeRow[]) {
  check(rows);
  const entries = [...rows]
    .sort((a, b) => (a.id < b.id ? -1 : a.id > b.id ? 1 : 0))
    .map(({ kind, source }) => ({ kind, source }));
  const text = JSON.stringify({ entries, format, version: 1 });
  if (new TextEncoder().encode(text).byteLength > 950000) throw Error("size");
  return text;
}

export function decodeExchange(text: string) {
  if (typeof text !== "string") invalid();
  if (new TextEncoder().encode(text).byteLength > 950000) throw Error("size");
  const rows = envelope.parse(JSON.parse(text)).entries.map(unpack);
  // Canonical re-encoding also detects keys collapsed by JSON.parse.
  const canonical = encodeExchange(rows);
  if (!text.startsWith(canonical) || !/^[\r\n]*$/.test(text.slice(canonical.length))) invalid();
  return rows;
}

// Never silently strip unknown fields or repair older measurements for transfer.
// Object insertion order in IndexedDB is immaterial. Array order is significant.
export function equivalent(a: unknown, b: unknown, strictSnapshot = false): boolean {
  if (Object.is(a, b)) return true;
  if (
    !a ||
    !b ||
    typeof a !== "object" ||
    typeof b !== "object" ||
    Array.isArray(a) !== Array.isArray(b)
  )
    return false;
  if (strictSnapshot) {
    if (Array.isArray(a) && Array.isArray(b)) {
      if (a.length !== b.length) return false;
    } else if (
      Object.getPrototypeOf(a) !== Object.prototype ||
      Object.getPrototypeOf(b) !== Object.prototype
    )
      return false;
  }
  const keys = Object.keys(a);
  return (
    keys.length === Object.keys(b).length &&
    keys.every(
      (k) =>
        Object.hasOwn(b, k) &&
        equivalent(
          (a as Record<string, unknown>)[k],
          (b as Record<string, unknown>)[k],
          strictSnapshot,
        ),
    )
  );
}

// Legacy restore can promote an identical full record to Web history.
// Delete only an exact copy. A conflicting source is never a replacement.
export function reconcileArchive(archive: unknown, records: TrainingRecord[]) {
  if (archive === undefined || !records.length) return;
  if (typeof archive !== "string") invalid();
  const imported = decodeExchange(archive);
  const indexed = new Map(imported.map((row) => [row.id, row]));
  // Keep checking the original index after a match. A later legacy record
  // may use a different spelling of that UUID within the same transaction.
  const matched = new Set<string>();
  for (const record of records) {
    const prior = indexed.get(identity(record.sessionId));
    if (!prior) continue;
    const candidate =
      record.module === "direction" && record.status === "completed" ? webRow(record) : null;
    if (
      prior.kind === "web-trials" &&
      candidate?.source === prior.source &&
      equivalent(record, JSON.parse(prior.source))
    )
      matched.add(prior.id);
    else throw Error("conflict");
  }
  if (matched.size) return encodeExchange(imported.filter((row) => !matched.has(row.id)));
}

export function exchangeState(records: TrainingRecord[], archive: unknown) {
  const imported =
    archive === undefined ? [] : typeof archive === "string" ? decodeExchange(archive) : invalid();
  const local: ExchangeRow[] = [];
  const reserved = new Set<string>();
  let excluded = 0;
  for (const record of records) {
    const id = identity(record.sessionId);
    if (record.module === "direction" && record.status === "completed") {
      try {
        const row = webRow(record);
        if (!equivalent(record, JSON.parse(row.source))) invalid();
        local.push(row);
        continue;
      } catch {
        excluded++;
      }
    }
    reserved.add(id);
  }
  const rows = mergeExchange(local, imported);
  function union(incoming: ExchangeRow[]) {
    const merged = mergeExchange(rows, incoming);
    if (merged.some((r) => reserved.has(r.id))) throw Error("conflict");
    return merged;
  }
  union([]);
  return { rows, imported, excluded, union };
}
