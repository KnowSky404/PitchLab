import "fake-indexeddb/auto";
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
  await reopened.remove("1");
  expect((await reopened.load()).sessions).toEqual([fixture("2")]);
  await reopened.remove();
  expect(await reopened.load()).toMatchObject({
    sessions: [],
    skipped: 0,
    settings: { theme: "dark" },
  });
  await reopened.close();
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
