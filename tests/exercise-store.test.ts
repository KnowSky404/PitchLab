import "fake-indexeddb/auto";
import { afterEach, expect, test } from "bun:test";
import { deleteDB, openDB } from "idb";
import { exerciseLimits, validator } from "../src/storage/exercises/format";
import { exerciseStore } from "../src/storage/exercises/store";
import { fixtureAttempt, fixtureContract, fixtureStore } from "./fixtures/exercises";

const name = "pitchlab-exercises";
afterEach(async () => {
  await deleteDB(name);
});
const wrap = (...attempts: unknown[]) => ({
  format: name,
  version: 1,
  exportedAt: "2026-01-02T00:00:00.000Z",
  attempts,
});
const file = (data: unknown) => new Blob([JSON.stringify(data)]);
const a = fixtureAttempt(10);
const b = fixtureAttempt(11);
const c = fixtureAttempt(12);

test("copy before the first await, immutable reads, selected/all export, clear and repeat restore", async () => {
  const db = fixtureStore();
  const input = fixtureAttempt(10);
  const pending = db.save(input);
  input.trials[0].events[0].peakGain = 1;
  await pending;
  await db.save(b);
  const review = await fixtureStore().review();
  expect(review.attempts.map((x) => x.row)).toEqual([a, b]);
  expect(review.attempts[0].summary).toEqual({ correct: 1, total: 2, uniformChance: 0.5 });
  expect(Object.isFrozen(review.attempts[0].row.trials[0].events[0])).toBe(true);
  const all = review.exportAll();
  expect(JSON.parse(all).attempts).toEqual([a, b]);
  const selected = review.exportSelected([b.attemptId]);
  expect(JSON.parse(selected).attempts).toEqual([b]);
  for (const ids of [[], [c.attemptId], [a.attemptId, a.attemptId]])
    expect(() => review.exportSelected(ids)).toThrow();
  await expect(review.deleteReviewed(c.attemptId)).rejects.toThrow();
  await review.deleteReviewed(b.attemptId);
  expect((await db.review()).attempts).toHaveLength(1);
  const restore = await db.previewImport(new Blob([all]));
  expect(restore).toMatchObject({ additions: 1, duplicates: 1 });
  expect((await db.review()).attempts).toHaveLength(1);
  expect(await restore.confirm()).toBe(1);
  await expect(restore.confirm()).rejects.toThrow("stale");
  const repeat = await db.previewImport(new Blob([all]));
  expect(repeat).toMatchObject({ additions: 0, duplicates: 2 });
  expect(await repeat.confirm()).toBe(0);
  await (await db.review()).clearReviewed();
  expect((await db.review()).attempts).toHaveLength(0);
  expect(await (await db.previewImport(new Blob([selected]))).confirm()).toBe(1);
  expect((await db.review()).attempts[0].row).toEqual(b);
});

test("a closed registry, strict fields, complete chronology and protocol truth are required", async () => {
  const db = fixtureStore();
  await expect(exerciseStore([]).save(a)).rejects.toThrow("unsupported");
  expect(() => exerciseStore([fixtureContract, fixtureContract])).toThrow("duplicate");
  for (const answers of [[0], [0, 2], [0, 0.5], [0, NaN]]) {
    expect(() => validator([{ ...fixtureContract, answers: () => answers }])(a)).toThrow();
  }
  const [first, last] = a.trials;
  const altered = (change: object) => ({ trials: [first, { ...last, ...change }] });
  const badEvent = (change: object) =>
    altered({ events: [last.events[0], { ...last.events[1], ...change }] });
  for (const change of [
    { schemaVersion: 2 },
    { protocolVersion: 2 },
    { protocolId: "pitch-direction" },
    { appVersion: "personal" },
    { attemptId: a.attemptId.toUpperCase() },
    { attemptId: "device" },
    { attemptId: a.attemptId.replace("-4000-", "-1000-") },
    { mode: "demo" },
    { status: "abandoned" },
    { endedAt: null },
    { startedAt: "2026-02-30T00:00:00.000Z" },
    { endedAt: "2025-12-31T00:00:00.000Z" },
    { durationMs: 500 },
    { durationMs: Infinity },
    { conditions: { ...a.conditions, tuningHz: 442 } },
    { conditions: { ...a.conditions, volume: 0 } },
    { conditions: { ...a.conditions, alternatives: 3 } },
    { conditions: { ...a.conditions, guess: "adaptive" } },
    { conditions: { ...a.conditions, deviceId: "forbidden" } },
    { trials: [first] },
    { plannedTrials: 1 },
    { summary: { correct: 2 } },
    { notes: "forbidden" },
    { token: "forbidden" },
    altered({ order: 1 }),
    altered({ response: null }),
    altered({ response: 2 }),
    altered({ responseMs: -1 }),
    altered({ valid: false }),
    altered({ reason: "cancelled" }),
    altered({ correct: true }),
    altered({ replays: 33 }),
    { ...altered({ replays: 1 }), mode: "assessment" },
    altered({ events: first.events }),
    badEvent({ frequencyHz: 450 }),
    badEvent({ peakGain: 0.17 }),
    badEvent({ onsetMs: 50 }),
    badEvent({ waveform: "square" }),
    badEvent({ pcm: [1] }),
    badEvent({ trace: [42] }),
  ]) {
    const bad = { ...a, ...change };
    await expect(db.save(bad)).rejects.toThrow();
    await expect(db.previewImport(file(wrap(b, bad)))).rejects.toThrow();
  }
  expect((await db.review()).attempts).toEqual([]);
  await db.save({ ...a, mode: "assessment", ...altered({ response: 1 }) });
  expect((await db.review()).attempts[0].summary.correct).toBe(2);
});

test("unsupported backups, malformed UTF-8, duplicate keys and excess sizes fail before writing", async () => {
  const db = fixtureStore();
  const text = JSON.stringify(wrap(a));
  const oversized = new Blob([" ".repeat(exerciseLimits.backupBytes + 1)]);
  let read = false;
  oversized.arrayBuffer = async () => {
    read = true;
    return new ArrayBuffer(0);
  };
  for (const bad of [
    oversized,
    new Blob([new Uint8Array([0xff])]),
    new Blob(["\uFEFF", text]),
    new Blob([text.replace('"version":1', '"version":1,"version":1')]),
    new Blob([text.replace('"response":0', '"response":2,"response":0')]),
    new Blob([text.slice(0, -2)]),
    new Blob(["[".repeat(10000)]),
    file({ ...wrap(a), version: 2 }),
    file({ ...wrap(a), extra: true }),
    file({ ...wrap(a), format: "pitchlab" }),
    file({ ...wrap(a), exportedAt: "yesterday" }),
    file(wrap(...Array(257).fill(a))),
    file(wrap({ ...a, trials: Array(129).fill(a.trials[0]) })),
    file(
      wrap({ ...a, trials: [{ ...a.trials[0], events: Array(33).fill(a.trials[0].events[0]) }] }),
    ),
    file(wrap(a, a)),
    file(wrap(a, { ...a, durationMs: 4000 })),
  ])
    await expect(db.previewImport(bad)).rejects.toThrow();
  expect(read).toBe(false);
  expect((await db.review()).attempts).toEqual([]);
});

test("overlapping saves, stale previews, changed content under one ID and conflicting imports", async () => {
  const db = fixtureStore();
  const other = fixtureStore();
  const both = await Promise.allSettled([db.save(a), other.save(a)]);
  expect(both.filter((t) => t.status === "fulfilled")).toHaveLength(1);
  await expect(db.save(a)).rejects.toThrow("duplicate");
  await expect(other.save({ ...a, durationMs: 3001 })).rejects.toThrow("conflict");
  await expect(db.previewImport(file(wrap(b, { ...a, durationMs: 3001 })))).rejects.toThrow(
    "conflict",
  );
  const review = await db.review();
  const prior = await db.previewImport(file(wrap(c)));
  await (await other.review()).deleteReviewed(a.attemptId);
  await other.save({ ...a, durationMs: 3001 });
  await expect(prior.confirm()).rejects.toThrow("stale");
  await expect(review.deleteReviewed(a.attemptId)).rejects.toThrow("stale");
  await expect(review.clearReviewed()).rejects.toThrow("stale");
  const left = await db.previewImport(file(wrap(b)));
  const right = await other.previewImport(file(wrap(c)));
  const results = await Promise.allSettled([left.confirm(), right.confirm()]);
  expect(results.filter((r) => r.status === "fulfilled")).toHaveLength(1);
  expect((await db.review()).attempts).toHaveLength(2);
});

for (const fault of ["quota", "abort"]) {
  test(`a second-request ${fault} rolls back the batch and permits a deliberate retry`, async () => {
    const db = fixtureStore();
    await db.save(a);
    const preview = await db.previewImport(file(wrap(b, c)));
    const add = IDBObjectStore.prototype.add;
    let requests = 0;
    IDBObjectStore.prototype.add = function (value, key) {
      if (this.name === "attempts" && ++requests === 2) {
        if (fault === "abort") this.transaction.abort();
        else throw new DOMException("full", "QuotaExceededError");
      }
      return add.call(this, value, key);
    };
    try {
      await expect(preview.confirm()).rejects.toThrow();
    } finally {
      IDBObjectStore.prototype.add = add;
    }
    expect(requests).toBe(2);
    expect((await db.review()).attempts.map((x) => x.row)).toEqual([a]);
    expect(await preview.confirm()).toBe(2);
  });
}

test("malformed local rows and future DB versions block changes without a repair or downgrade", async () => {
  const db = fixtureStore();
  await db.save(a);
  const prior = await db.review();
  const raw = await openDB(name, 1);
  for (const bad of [
    undefined,
    JSON.stringify(b),
    JSON.stringify({ ...a, status: "incomplete" }),
    "a".repeat(65537),
  ]) {
    await raw.put("attempts", bad, a.attemptId);
    await expect(db.review()).rejects.toThrow();
    await expect(db.save(c)).rejects.toThrow();
    await expect(prior.clearReviewed()).rejects.toThrow();
    expect(await raw.getAll("attempts")).toEqual([bad]);
  }
  raw.close();
  const future = await openDB(name, 2);
  await expect(db.review()).rejects.toThrow();
  await expect(db.save(b)).rejects.toThrow();
  expect(await future.count("attempts")).toBe(1);
  future.close();
});

test("a full collection stays exportable and cannot be extended by save or import", async () => {
  const db = fixtureStore();
  const rows = Array.from({ length: exerciseLimits.attempts }, (_, i) => fixtureAttempt(i));
  const plan = await db.previewImport(file(wrap(...rows)));
  expect(await plan.confirm()).toBe(rows.length);
  const extra = fixtureAttempt(555);
  await expect(db.save(extra)).rejects.toThrow("capacity");
  await expect(db.previewImport(file(wrap(extra)))).rejects.toThrow("capacity");
  const all = (await db.review()).exportAll();
  expect((await db.previewImport(new Blob([all]))).duplicates).toBe(rows.length);
});

test("single save quota failure leaves the supplied attempt available for same-ID retry", async () => {
  const db = fixtureStore();
  const original = IDBObjectStore.prototype.add;
  IDBObjectStore.prototype.add = function (value, key) {
    if (this.name === "attempts") throw new DOMException("full", "QuotaExceededError");
    return original.call(this, value, key);
  };
  try {
    await expect(db.save(a)).rejects.toThrow("full");
  } finally {
    IDBObjectStore.prototype.add = original;
  }
  expect((await db.review()).attempts).toHaveLength(0);
  await db.save(a);
  expect((await db.review()).attempts[0].row).toEqual(a);
});

test("byte caps protect individual rows and keep a nearly full store exportable", async () => {
  // A dense test-only protocol keeps the size test independent of later exercises.
  const db = exerciseStore([
    {
      protocolId: "fixture-dense",
      protocolVersion: 1,
      answers: (record) => record.trials.map(() => 0),
    },
  ]);
  function dense(index: number, count: number) {
    const row = fixtureAttempt(index);
    const trials = Array.from({ length: count }, (_, i) => ({
      ...row.trials[0],
      order: i + 1,
      events: Array.from({ length: 4 }, (_, j) => ({
        ...row.trials[0].events[0],
        onsetMs: j * 100,
      })),
    }));
    return {
      ...row,
      protocolId: "fixture-dense",
      durationMs: 100000,
      endedAt: "2026-01-01T00:01:40.000Z",
      plannedTrials: count,
      trials,
    };
  }
  const tooLarge = dense(1, 128);
  expect(file(tooLarge).size).toBeGreaterThan(exerciseLimits.attemptBytes);
  await expect(db.save(tooLarge)).rejects.toThrow("attempt too large");
  await expect(db.previewImport(file(wrap(tooLarge)))).rejects.toThrow("attempt too large");
  const count = Math.floor((exerciseLimits.backupBytes - 256) / (file(dense(1, 90)).size + 1));
  const rows = Array.from({ length: count }, (_, i) => dense(i, 90));
  const preview = await db.previewImport(file(wrap(...rows)));
  expect(await preview.confirm()).toBe(count);
  const extra = dense(count, 90);
  await expect(db.save(extra)).rejects.toThrow("capacity");
  await expect(db.previewImport(file(wrap(extra)))).rejects.toThrow("capacity");
  const output = (await db.review()).exportAll();
  expect(output.length).toBeLessThanOrEqual(exerciseLimits.backupBytes);
  expect(JSON.parse(output).attempts).toHaveLength(count);
}, 20000);
