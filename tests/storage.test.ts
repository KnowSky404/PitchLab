import "fake-indexeddb/auto";
import { comparisons, csv, report, groups } from "../src/storage/analysis";
import { expect, test } from "bun:test";
import { openDB } from "idb";
import { repository } from "../src/storage";
import { defaults } from "../src/storage/schema";
import { Training } from "../src/domain/training/session";
import { protocol } from "../src/domain/training/protocol";
function fixture(id: string) {
  const s = new Training(protocol("practice", 100), 35, id, () => 0.3, {
    now: () => 1,
    iso: () => new Date(0).toISOString(),
  });
  s.play();
  s.played();
  s.answer("higher");
  s.stop("abandoned");
  return s.snapshot();
}
test("migrate without losing sessions, validate, recompute, export and delete", async () => {
  const old = await openDB("migration", 1, {
    upgrade(db) {
      db.createObjectStore("sessions", { keyPath: "sessionId" });
    },
  });
  const original = fixture("1");
  await old.put("sessions", { ...original, summary: { accuracy: 1000 } });
  await old.put("sessions", { ...fixture("bad"), trials: [{}] });
  old.close();
  const db = repository("migration");
  expect(await db.load()).toEqual({ sessions: [original], settings: defaults, skipped: 1 });
  await db.save(fixture("2"));
  await db.configure({ ...defaults, theme: "dark" });
  await db.close();
  const reopened = repository("migration");
  expect((await reopened.load()).settings.theme).toBe("dark");
  const data = JSON.parse(await reopened.export());
  expect(data.sessions).toHaveLength(2);
  expect(data.sessions).toContainEqual(original);
  expect(data.exportVersion).toBe(1);
  await (await reopened.review()).removeReviewed("1");
  expect((await reopened.load()).sessions).toEqual([fixture("2")]);
  await expect((await reopened.review()).removeReviewed()).rejects.toThrow("invalid");
  const legacy = await openDB("migration", 3);
  expect(await legacy.get("sessions", "bad")).toBeDefined();
  await legacy.put("sessions", { sessionId: "bad", invalid: new Date(0) });
  expect(JSON.parse(await reopened.export())).toMatchObject({
    sessions: [fixture("2")],
    skipped: 1,
  });
  expect((await legacy.get("sessions", "bad")).invalid).toEqual(new Date(0));
  await legacy.delete("sessions", "bad");
  legacy.close();
  await (await reopened.review()).removeReviewed();
  expect(await reopened.load()).toMatchObject({
    sessions: [],
    skipped: 0,
    settings: { theme: "dark" },
  });
  await reopened.close();
});
test("a reviewed Web export needs the same readable sessions across connections", async () => {
  const db = repository("reviewed-export");
  const other = repository("reviewed-export");
  const original = fixture("a");
  await db.save(original);
  const legacy = await openDB("reviewed-export", 3);
  await legacy.put("sessions", { ...original, summary: new Date(0) });
  expect(JSON.parse(await db.export())).toMatchObject({ sessions: [original], skipped: 0 });
  expect((await legacy.get("sessions", "a")).summary).toEqual(new Date(0));
  legacy.close();
  const first = await db.review();
  await other.configure({ ...defaults, theme: "dark" });
  expect(await first.sessionsCurrent()).toBe(true);
  await other.save({ ...original, durationMs: original.durationMs + 1 });
  expect(await first.sessionsCurrent()).toBe(false);
  const updated = await db.review();
  await other.save(fixture("b"));
  expect(await updated.sessionsCurrent()).toBe(false);
  const both = await db.review();
  await (await other.review()).removeReviewed("a");
  expect(await both.sessionsCurrent()).toBe(false);
  expect(JSON.parse(await db.export()).sessions).toEqual([fixture("b")]);
  await db.close();
  await other.close();
});
test("validation and write errors propagate to UI", async () => {
  const db = repository("failure");
  const s = fixture("a");
  await expect(db.save({ ...s, status: "completed" })).rejects.toThrow();
  await expect(db.configure({ ...defaults, volume: 150 })).rejects.toThrow();
  await db.close();
  await expect(db.save(s)).rejects.toThrow();
});
test("sync merges atomically, rejects corrupt snapshots, duplicate IDs and conflicting sessions", async () => {
  const db = repository("restore");
  await db.save(fixture("local"));
  const s = fixture("remote");
  const backup = { ...(await db.snapshot()), sessions: [s], settings: { ...defaults, volume: 20 } };
  for (const bad of [
    { syncVersion: 2 },
    { sessions: [s, s] },
    { sessions: [s, {}] },
    { settings: { ...defaults, token: "forbidden" } },
  ]) {
    await expect(db.restore({ ...backup, ...bad })).rejects.toThrow();
  }
  expect((await db.load()).settings).toEqual(defaults);
  await db.restore(backup);
  await db.restore(backup);
  expect((await db.load()).sessions).toHaveLength(2);
  await expect(
    db.restore({
      ...backup,
      settings: defaults,
      sessions: [fixture("unused"), { ...s, durationMs: 45 }],
    }),
  ).rejects.toThrow("conflict");
  expect((await db.load()).sessions).toHaveLength(2);
  expect((await db.load()).settings.volume).toBe(20);
  await db.close();
});

import {
  begin,
  measure,
  parseVocal,
  protocol as vocalProtocol,
  type Config,
} from "../src/domain/vocal/session";
import { parseBackup } from "../src/storage/sync";
test("v2 database upgrade, mixed history, trace verification, import and sync", async () => {
  const old = await openDB("mixed", 2, {
    upgrade(db) {
      db.createObjectStore("sessions", { keyPath: "sessionId" });
      db.createObjectStore("settings");
    },
  });
  await old.put("sessions", fixture("old"));
  await old.put("settings", { ...defaults, volume: 47 }, "user");
  old.close();
  const db = repository("mixed");
  const c: Config = {
    kind: "matching",
    feedback: "guided",
    minHz: 200,
    maxHz: 240,
    targets: [220],
    source: "fixed",
    holdMs: 500,
    tolerance: 50,
  };
  const s = begin(
    c,
    "v",
    new Date(0).toISOString(),
    30,
    { device: "", system: "", output: "", microphone: "", volume: "", noise: "", notes: "" },
    {
      rateHz: 48000,
      sampleRate: null,
      channelCount: 1,
      autoGainControl: false,
      echoCancellation: false,
      noiseSuppression: null,
    },
  );
  await db.save(s);
  const t = measure(
    c,
    "v-1",
    220,
    Array.from({ length: 125 }, (_, i) => [40 * i, 220]),
    true,
  );
  const done = parseVocal({
    ...s,
    trials: [t],
    durationMs: 6500,
    endedAt: new Date(6500).toISOString(),
    status: "completed",
  });
  expect(() => parseVocal({ ...done, trials: [{ ...t, trace: [] }] })).toThrow();
  expect(() =>
    parseVocal({ ...done, protocol: { ...done.protocol, protocolVersion: 9 } }),
  ).toThrow();
  expect(() => vocalProtocol({ ...c, minHz: 230 })).toThrow();
  expect(() =>
    parseVocal({
      ...done,
      trials: [{ ...t, trace: null, metrics: { ...t.metrics, frames: 1, qualifiedMs: 0 } }],
    }),
  ).toThrow();
  expect(
    parseVocal({ ...done, trials: [{ ...t, metrics: { ...t.metrics, maeCents: 1e-10 } }] }).summary
      .successful,
  ).toBe(1);
  const assessment = parseVocal({
    ...done,
    protocol: vocalProtocol({ ...c, feedback: "unassisted" }),
    durationMs: 20000,
    endedAt: new Date(20000).toISOString(),
    trials: [1, 2, 3].map((n) => ({ ...t, trialId: `v-${n}` })),
  });
  expect(comparisons([done, assessment])[0].unassisted.n).toBe(3);
  expect(comparisons([done, { ...assessment, volume: 33 }])).toHaveLength(0);
  await db.save(done);
  await expect(db.save(s)).rejects.toThrow();
  const b = await db.snapshot();
  expect(b.syncVersion).toBe(2);
  const fixtureText = await Bun.file(
    new URL("../shared/test-vectors/direction-exchange-v1.txt", import.meta.url),
  ).text();
  const empty = '{"entries":[],"format":"pitchlab-direction","version":1}';
  expect((await db.directionSnapshot()).rows).toHaveLength(0);
  await db.confirmDirection(empty, fixtureText, true, new AbortController().signal);
  expect((await db.load()).exchanged).toHaveLength(2);
  expect(await db.snapshot()).toEqual(b); // Preserve preferences, vocal measurements and trace.
  expect(b.settings.volume).toBe(47);
  expect(csv(b.sessions, true)).toContain("maeCents");
  expect(csv(b.sessions, false)).toContain("successRate");
  expect(report(b.sessions)).toContain("vocal-matching v1");
  expect(
    groups([
      done,
      { ...done, volume: 43 },
      { ...done, capture: { ...done.capture, rateHz: 44100 } },
    ]),
  ).toHaveLength(3);
  expect(csv([{ ...done, sessionId: "=1+1" }], false)).toContain("'=1+1");
  expect(() => parseBackup({ ...b, schemaVersion: 1, syncVersion: 1 })).toThrow();
  const copy = repository("copy");
  const json = JSON.parse(await db.export());
  await copy.importJSON(json);
  await copy.importJSON(json);
  expect((await copy.snapshot()).sessions).toEqual(b.sessions);
  expect((await copy.snapshot()).settings).toEqual(defaults);
  await expect(copy.importJSON({ ...json, exportVersion: 3 })).rejects.toThrow();
  const conflict = await copy
    .restore({ ...b, sessions: [{ ...done, volume: 90 }] })
    .catch((e) => e.message);
  expect(conflict).toBe("conflict");
  await copy.restore(b);
  await expect(openDB("mixed", 2)).rejects.toThrow();
  await copy.close();
  await db.close();
});
