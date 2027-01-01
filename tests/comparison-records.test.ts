import "fake-indexeddb/auto";
import { afterEach, expect, test } from "bun:test";
import { deleteDB, openDB } from "idb";
import { fixture } from "./fixtures/comparisons";
import {
  comparisonStore as db,
  comparisonTask,
  validateComparison,
  completedComparison,
} from "../src/storage/exercises/comparisons";
import { backup, parseWire } from "../src/storage/exercises/format";
import { differences, start } from "../src/domain/training/comparison";

afterEach(async () => {
  await deleteDB("pitchlab-exercises");
});
test("production registry accepts both completed protocols, reconstructs task and score at grid boundaries", () => {
  for (const mode of ["practice", "assessment"] as const) {
    for (const d of [...differences, "gain"] as const) {
      for (const word of [0, 2 ** 31, 2 ** 32 - 1]) {
        const row = fixture(d, mode, 1, word);
        const checked = validateComparison(parseWire(JSON.stringify(row), true));
        expect(checked.row).toEqual(row);
        expect(Object.isFrozen(row.trials[0].events[0])).toBe(true);
        expect(comparisonTask(row)).toBe(d);
        expect(checked.summary.correct).toBe(row.plannedTrials / 2);
        const changed = structuredClone(row);
        Object.assign(changed.trials[0], { response: 1 });
        expect(
          Math.abs(validateComparison(changed).summary.correct - checked.summary.correct),
        ).toBe(1);
      }
    }
  }
});
const a = fixture(400, "assessment", 1, 2 ** 31);
const b = fixture("gain", "practice", 2);
test("rejects incomplete blocks, edited conditions, off-grid pairs, unsupported tasks and fabricated scores", () => {
  expect(() =>
    completedComparison(
      start(25, "practice", 35, () => 0),
      {
        startedAt: a.startedAt,
        endedAt: a.endedAt,
        startMs: 0,
        sampleRateHz: 48000,
        attemptId: a.attemptId,
      },
    ),
  ).toThrow();
  for (const row of [a, b]) {
    for (const change of [
      { trials: row.trials.slice(1) },
      { plannedTrials: 1 },
      { summary: { correct: 0 } },
      { protocolVersion: 2 },
      { protocolId: "fixture-pulses" },
      { protocolId: row === a ? b.protocolId : a.protocolId },
      { mode: row === a ? "practice" : "assessment" },
      { conditions: { ...row.conditions, alternatives: 3 } },
      { durationMs: 1000 },
      { status: "aborted" },
    ])
      expect(() => validateComparison({ ...row, ...change })).toThrow();
    const [first, ...rest] = row.trials;
    const [x, y] = first.events;
    for (const events of [
      [x],
      [y, x],
      [x, y, x],
      [x, { ...y, onsetMs: 601 }],
      [{ ...x, attackMs: 13 }, y],
      [{ ...x, releaseMs: 26 }, y],
      [x, { ...y, durationMs: 399 }],
      [{ ...x, peakGain: 0.12 }, y],
      [x, { ...y, frequencyHz: y.frequencyHz + 0.1 }],
      [x, { ...y, peakGain: y.peakGain === 0.08 ? 0.16 : 0.08 }],
      [
        { ...x, frequencyHz: x.frequencyHz + 0.00001 },
        { ...y, frequencyHz: y.frequencyHz + 0.00001 },
      ],
    ]) {
      expect(() =>
        validateComparison({ ...row, trials: [{ ...first, events }, ...rest] }),
      ).toThrow();
    }
  }
  const replacement = fixture(25, "assessment", 3);
  for (const events of [
    replacement.trials[0].events,
    a.trials[0].events.map((e) => ({ ...e, frequencyHz: e.frequencyHz * (1 + 1e-11) })),
  ])
    expect(() =>
      validateComparison({ ...a, trials: [{ ...a.trials[0], events }, ...a.trials.slice(1)] }),
    ).toThrow();
  expect(() =>
    validateComparison({ ...a, trials: [{ ...a.trials[0], replays: 1 }, ...a.trials.slice(1)] }),
  ).toThrow();
});
test("reviewed insert consumes once, rechecks entire store, copies input and recognizes only an identical retry", async () => {
  const empty = await db.review();
  const input = structuredClone(a);
  const save = empty.previewSave(input);
  Object.assign(input, { durationMs: 1 });
  await save.confirm(new AbortController().signal);
  await expect(empty.verify()).rejects.toThrow("stale");
  await expect(empty.previewSave(b).confirm(new AbortController().signal)).rejects.toThrow("stale");
  const current = await db.review();
  expect(current.attempts[0].row).toEqual(a);
  expect(current.previewSave(a).present).toBe(true);
  expect(() => current.previewSave({ ...a, durationMs: 50000 })).toThrow("conflict");
  await expect(empty.previewImport(new Blob([backup([b])]))).rejects.toThrow("stale");
  await current.clearReviewed();
  await expect(save.confirm(new AbortController().signal)).rejects.toThrow();
});
test("a revoked signal before or during confirmation cannot leave a partial write", async () => {
  const review = await db.review();
  const stopped = new AbortController();
  stopped.abort();
  const save = review.previewSave(a);
  await expect(save.confirm(stopped.signal)).rejects.toThrow();
  await expect(save.confirm(new AbortController().signal)).rejects.toThrow();
  const plan = await review.previewImport(new Blob([backup([a, b])]));
  const original = IDBObjectStore.prototype.add;
  const controller = new AbortController();
  IDBObjectStore.prototype.add = function (value, key) {
    const req = original.call(this, value, key);
    req.addEventListener("success", () => controller.abort());
    return req;
  };
  try {
    await expect(plan.confirm(controller.signal)).rejects.toThrow();
  } finally {
    IDBObjectStore.prototype.add = original;
  }
  expect((await db.review()).attempts).toHaveLength(0);
  await review.previewSave(a).confirm(new AbortController().signal);
  const next = await db.review();
  await expect(next.deleteReviewed(a.attemptId, stopped.signal)).rejects.toThrow();
  await expect(next.clearReviewed(stopped.signal)).rejects.toThrow();
  expect((await db.review()).attempts).toHaveLength(1);
});

test("a delayed restore read cannot open local storage after consent ends", async () => {
  const review = await db.review();
  const signal = new AbortController();
  const original = IDBFactory.prototype.open;
  let opens = 0;
  IDBFactory.prototype.open = function (name, version) {
    opens++;
    return original.call(this, name, version);
  };
  try {
    let release = () => {};
    const pause = new Promise<void>((resolve) => {
      release = resolve;
    });
    const file = new Blob([backup([a])]);
    const bytes = file.arrayBuffer.bind(file);
    file.arrayBuffer = async () => {
      await pause;
      return bytes();
    };
    const pending = review.previewImport(file, signal.signal);
    signal.abort();
    release();
    await expect(pending).rejects.toThrow();
    await expect(review.verify(signal.signal)).rejects.toThrow();
    await expect(db.review(signal.signal)).rejects.toThrow();
    expect(opens).toBe(0);
  } finally {
    IDBFactory.prototype.open = original;
  }
});

test("both protocols retain exact legacy and bounded prerelease versions without changing scores", () => {
  const versions = [
    "0.3.0-dev.1",
    "0.5.0",
    "0000.01.002",
    "0001.00.0003-dev.0000",
    "9999.9999.9999-dev.9999",
    "0.0.0-alpha.0",
    "0.5.0-beta.1",
    "0.5.0-beta.2",
    "1.2.3-rc.42",
    "9999.9999.9999-alpha.9999",
  ];
  for (const original of [a, b]) {
    const { summary } = validateComparison(original);
    for (const appVersion of versions) {
      const text = JSON.stringify({ ...original, appVersion });
      const checked = validateComparison(parseWire(text, true));
      expect(checked.text).toBe(text);
      expect(checked.summary).toEqual(summary);
    }
  }
});

test("new channels require an exact lowercase label and canonical bounded ASCII numbers", () => {
  const invalid = [
    "",
    "v0.5.0-beta.1",
    "0.5-beta.1",
    "0.5.0.0-rc.1",
    "0.5.0-beta",
    "0.5.0-alpha.",
    "0.5.0-rc.-1",
    "0.5.0-beta.+1",
    "0.5.0-beta.1.0",
    "0.5.0-rc.1+build",
    "0.5.0+build",
    "0.5.0-BETA.1",
    "0.5.0-preview.1",
    "0.5.0-dev.1-rc.1",
    "0.5.0-beta.１",
    "0.5.0-β.1",
    " 0.5.0-beta.1",
    "0.5.0-rc.1\n",
    "0.5.0-alpha.1 ",
    "0.5.0-dev.10000",
    "10000.0.0",
    `0.5.0-beta.${"1".repeat(41)}`,
  ];
  for (const channel of ["alpha", "beta", "rc"]) {
    for (const n of ["00", "01", "10000"]) {
      invalid.push(
        `${n}.0.0-${channel}.1`,
        `0.${n}.0-${channel}.1`,
        `0.0.${n}-${channel}.1`,
        `0.0.0-${channel}.${n}`,
      );
    }
  }
  for (const row of [a, b]) {
    for (const appVersion of invalid)
      expect(() => validateComparison({ ...row, appVersion })).toThrow("invalid attempt");
    const tooLong = JSON.stringify({ ...row, appVersion: "1".repeat(41) });
    expect(() => parseWire(tooLong, true)).toThrow("invalid text");
  }
});

test("a version-only change conflicts with the stored ID and invalidates pending reviews", async () => {
  const row = { ...a, appVersion: "00.5.0-dev.01" };
  const changed = { ...row, appVersion: "0.5.0-dev.1" };
  await (await db.review()).previewSave(row).confirm(new AbortController().signal);
  const current = await db.review();
  expect(current.previewSave(row).present).toBe(true);
  expect(() => current.previewSave(changed)).toThrow("conflict");
  const incoming = { ...b, appVersion: "0.5.0-beta.1" };
  await expect(current.previewImport(new Blob([backup([incoming, changed])]))).rejects.toThrow(
    "conflict",
  );
  await expect(current.previewImport(new Blob([backup([incoming, incoming])]))).rejects.toThrow(
    "duplicate",
  );
  const plan = await current.previewImport(new Blob([backup([incoming])]));
  // Simulate another tab replacing just the application version.
  const raw = await openDB("pitchlab-exercises");
  try {
    await raw.put("attempts", JSON.stringify(changed), row.attemptId);
    await expect(plan.confirm()).rejects.toThrow("stale");
    await expect(current.clearReviewed()).rejects.toThrow("stale");
    expect(await raw.getAll("attempts")).toEqual([JSON.stringify(changed)]);
  } finally {
    raw.close();
  }
});
