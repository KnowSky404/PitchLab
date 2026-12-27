import "fake-indexeddb/auto";
import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { openDB } from "idb";
import { repository } from "../src/storage";
import { parseBackup } from "../src/storage/sync";
import {
  decodeExchange,
  encodeExchange,
  exchangeState,
  identity,
  mergeExchange,
} from "../src/storage/exchange";
import { parseSession } from "../src/storage/schema";

const text = readFileSync(
  new URL("../shared/test-vectors/direction-exchange-v1.txt", import.meta.url),
  "utf8",
).trimEnd();
const [apple, web] = decodeExchange(text);
const original = parseSession(JSON.parse(web.source));
const signal = new AbortController().signal;

test("Web trials and Apple summaries survive a canonical round trip with source IDs intact", () => {
  expect(encodeExchange([web, apple])).toBe(text);
  expect(JSON.stringify(original)).toBe(web.source);
  expect(original.trials[0]).toMatchObject({ replayCount: 1, responseTimeMs: 125.875 });
  expect(apple).toMatchObject({ mode: "practice", level: 700, correct: 8, total: 10 });
  expect(JSON.parse(apple.source)).not.toHaveProperty("trials");
  expect(encodeExchange(exchangeState([original], encodeExchange([apple])).rows)).toBe(text);
  expect(mergeExchange([web], [web])).toEqual([web]);
  expect(identity(original.sessionId.replaceAll("-", ""))).toBe(web.id);
  expect(() => parseBackup(JSON.parse(text))).toThrow();
});

test("unknown data, duplicate IDs, aliases, missing trials and untrusted scores fail closed", () => {
  const data = JSON.parse(text);
  const [a, w] = data.entries;
  const row = JSON.parse(w.source);
  const wrong = { ...row, trials: row.trials.slice(1) };
  for (const entries of [
    [w, w],
    [a, a],
    [{ ...a, kind: "future" }],
    [{ ...a, notes: "extra" }],
    [{ ...a, source: a.source.replace('"correct":8', '"correct":11') }],
    [{ ...w, source: JSON.stringify(wrong) }],
    [{ ...w, source: JSON.stringify({ ...row, unknown: true }) }],
    [{ ...w, source: w.source.replace('"meanMs":130.375', '"meanMs":0') }],
    [
      a,
      {
        ...w,
        source: w.source.replaceAll(original.sessionId, apple.id.replaceAll("-", "").toLowerCase()),
      },
    ],
  ])
    expect(() => decodeExchange(JSON.stringify({ ...data, entries }))).toThrow();
  for (const bad of [
    text.replace('"version":1}', '"version":2}'),
    text.replace('"version":1}', '"version":1,"version":1}'),
    text + " ".repeat(950000),
    '{"entries":[],"format":"pitchlab-apple-history","version":1}',
  ])
    expect(() => decodeExchange(bad)).toThrow();
  expect(exchangeState([{ ...original, appVersion: "pre v1" }], undefined).excluded).toBe(1);
  expect(
    exchangeState([{ ...original, summary: { ...original.summary, meanMs: 1 } }], undefined)
      .excluded,
  ).toBe(1);
});

test("rejects noncanonical whitespace after a long newline suffix", () => {
  const long = encodeExchange([]) + "\n".repeat(800000);
  expect(decodeExchange(long)).toEqual([]);
  expect(() => decodeExchange(`${long} `)).toThrow("invalid");
});

test("atomic import remains separate after restart, legacy access, repeated import and clear", async () => {
  const name = "direction-interchange";
  const db = repository(name);
  await db.save(original);
  const base = await db.snapshot();
  const local = encodeExchange([web]);
  expect(encodeExchange((await db.directionSnapshot()).rows)).toBe(local);
  await db.confirmDirection(local, text, true, signal);
  await db.confirmDirection(text, text, true, signal);
  expect((await db.load()).exchanged).toEqual([apple]);
  expect(await db.snapshot()).toEqual(base);
  await db.close();
  const old = await openDB(name, 3);
  expect(await old.getAll("sessions")).toEqual([original]);
  expect(await old.get("settings", "user")).toBeUndefined();
  old.close();
  const reopened = repository(name);
  expect(encodeExchange((await reopened.directionSnapshot()).rows)).toBe(text);
  await (await reopened.review()).removeReviewed();
  expect((await reopened.directionSnapshot()).rows).toEqual([]);
  await reopened.close();
});

test("a final settings enqueue failure preserves the original error, sessions, archive and preferences", async () => {
  const db = repository("direction-restore-settings");
  await db.confirmDirection(encodeExchange([]), text, true, signal);
  const before = await db.snapshot();
  const incoming = {
    ...before,
    sessions: [original],
    settings: { ...before.settings, target: 89 },
  };
  const fault = new DOMException("synthetic", "QuotaExceededError");
  const put = IDBObjectStore.prototype.put;
  try {
    IDBObjectStore.prototype.put = function (value, ...keys) {
      if (this.name === "settings" && keys[0] === "user") throw fault;
      return put.call(this, value, ...keys);
    };
    expect(await db.restore(incoming).catch((error) => error)).toBe(fault);
  } finally {
    IDBObjectStore.prototype.put = put;
  }
  expect(await db.snapshot()).toEqual(before);
  const encoder = new TextEncoder();
  expect(await (await db.review()).originalArchive()).toEqual(encoder.encode(text));
  await db.restore(incoming);
  expect(await db.snapshot()).toEqual(incoming);
  expect(await (await db.review()).originalArchive()).toEqual(
    encoder.encode(encodeExchange([apple])),
  );
  await db.close();
});

test("legacy restore promotes only an identical full record, without resurrecting a deleted copy", async () => {
  const db = repository("direction-promotion");
  await db.confirmDirection(encodeExchange([]), text, true, signal);
  const restore = (s: typeof original) =>
    db.importJSON({ exportVersion: 1, schemaVersion: 1, sessions: [s] });
  await expect(restore({ ...original, durationMs: 8000 })).rejects.toThrow("conflict");
  expect((await db.load()).sessions).toEqual([]);
  const alias = parseSession(
    JSON.parse(web.source.replaceAll(original.sessionId, web.id.replaceAll("-", ""))),
  );
  for (const sessions of [
    [original, alias],
    [alias, original],
  ]) {
    await expect(db.importJSON({ exportVersion: 1, schemaVersion: 1, sessions })).rejects.toThrow(
      "conflict",
    );
    expect((await db.load()).sessions).toEqual([]);
    expect(encodeExchange((await db.directionSnapshot()).rows)).toBe(text);
  }
  await restore(original);
  expect((await db.load()).exchanged).toEqual([apple]);
  await (await db.review()).removeReviewed(original.sessionId);
  expect((await db.directionSnapshot()).rows).toEqual([apple]);
  await db.close();
});

test("stale confirmation, cancellation, ID collision and an incompatible local row cannot partially import", async () => {
  const db = repository("direction-conflict");
  const empty = encodeExchange([]);
  await db.save(original);
  const before = encodeExchange([web]);
  await expect(db.confirmDirection(empty, text, true, signal)).rejects.toThrow("conflict");
  await expect(db.confirmDirection(before, text, true, AbortSignal.abort())).rejects.toThrow();
  const altered = text.replace("12303.75", "12304.75");
  await expect(db.confirmDirection(before, altered, true, signal)).rejects.toThrow("conflict");
  expect((await db.load()).exchanged).toBeUndefined();
  expect((await db.load()).sessions).toEqual([original]);
  const blocked = { ...original, appVersion: "unsupported version" };
  expect(() => exchangeState([blocked], undefined).union([apple, web])).toThrow("conflict");
  await db.close();
});

test("archive-only clear cannot discard invalid, unsupported or non-round-trippable originals", async () => {
  const name = "archive-only-protection";
  const db = repository(name);
  await db.load();
  const raw = await openDB(name, 3);
  const key = "pitchlab-direction-v1";
  for (const value of [undefined, null, {}, "\ud800", "", text.slice(0, -1), text + " "]) {
    await raw.put("settings", value, key);
    const review = await db.review();
    expect(review.data.exchangeError).toBe(true);
    await expect(review.removeReviewed()).rejects.toThrow();
    expect(await raw.getAll("settings", key)).toEqual([value]);
    if (typeof value !== "string" || value === "\ud800")
      await expect(review.originalArchive()).rejects.toThrow();
    else expect(await review.originalArchive()).toEqual(new TextEncoder().encode(value));
  }
  raw.close();
  await db.close();
});

test("review binds selection, range and exact shared source including UUID aliases", async () => {
  const name = "reviewed-scope";
  const db = repository(name);
  await db.save(original);
  const raw = await openDB(name, 3);
  const key = "pitchlab-direction-v1";
  const first = await db.review();
  const alias = parseSession(
    JSON.parse(web.source.replaceAll(original.sessionId, web.id.replaceAll("-", ""))),
  );
  await db.save(alias);
  await expect(first.removeReviewed()).rejects.toThrow();
  for (const archive of [undefined, text]) {
    if (archive) await raw.put("settings", archive, key);
    const review = await db.review();
    for (const target of [undefined, original.sessionId, alias.sessionId]) {
      await expect(review.removeReviewed(target)).rejects.toThrow();
      expect(await raw.count("sessions")).toBe(2);
      expect(await raw.get("settings", key)).toBe(archive);
    }
  }
  await raw.delete("sessions", alias.sessionId);
  const reviewed = await db.review();
  await raw.put("settings", text + "\n", key);
  await expect(reviewed.originalArchive()).rejects.toThrow();
  await expect(reviewed.removeReviewed(original.sessionId)).rejects.toThrow();
  expect(await raw.getAll("sessions")).toEqual([original]);
  expect(await raw.get("settings", key)).toBe(text + "\n");
  raw.close();
  await db.close();
});

test("reviewed delete preserves another Web record, the other shared source and CRLF", async () => {
  const name = "reviewed-exact";
  const db = repository(name);
  await db.save(original);
  const other = parseSession(JSON.parse(web.source.replaceAll(original.sessionId, "unrelated")));
  await db.save(other);
  const raw = await openDB(name, 3);
  const key = "pitchlab-direction-v1";
  await raw.put("settings", text + "\r\n", key);
  const review = await db.review();
  await review.removeReviewed(original.sessionId);
  expect(await raw.getAll("sessions")).toEqual([other]);
  expect(await raw.get("settings", key)).toBe(encodeExchange([apple]) + "\r\n");
  await expect(review.removeReviewed(other.sessionId)).rejects.toThrow();
  expect(await raw.getAll("sessions")).toEqual([other]);
  raw.close();
  await db.close();
});

test("only a missing key permits a first exchange; a damaged value blocks preview and confirmation", async () => {
  const name = "presence-check";
  const db = repository(name);
  await db.save(original);
  const raw = await openDB(name, 3);
  const key = "pitchlab-direction-v1";
  const expected = encodeExchange((await db.directionSnapshot()).rows);
  const before = await db.review();
  const backup = await db.snapshot();
  const extra = parseSession(JSON.parse(web.source.replaceAll(original.sessionId, "unrelated")));
  for (const value of [undefined, null, false, 0, { source: text }]) {
    await raw.put("settings", value, key);
    await expect(db.confirmDirection(expected, text, true, signal)).rejects.toThrow();
    await expect(db.confirmDirection(expected, text, false, signal)).rejects.toThrow();
    await expect(db.directionSnapshot()).rejects.toThrow();
    await expect(before.removeReviewed(original.sessionId)).rejects.toThrow();
    await expect(db.restore({ ...backup, sessions: [extra] })).rejects.toThrow();
    await expect(
      db.importJSON({ schemaVersion: 1, exportVersion: 1, sessions: [extra] }),
    ).rejects.toThrow();
    expect(await raw.getAll("settings", key)).toEqual([value]);
    expect(await raw.getAll("settings", "user")).toEqual([]);
    expect(await raw.getAll("sessions")).toEqual([original]);
    expect(await db.snapshot()).toEqual(backup);
  }
  await raw.delete("settings", key);
  await db.confirmDirection(expected, text, true, signal);
  expect(await raw.getAll("settings", key)).toEqual([encodeExchange([apple])]);
  expect(await raw.getAll("sessions")).toEqual([original]);
  raw.close();
  await db.close();
});

test("restore rejects UUID aliases atomically even without a shared archive", async () => {
  const name = "restore-identities";
  const db = repository(name);
  const copy = (id: string) =>
    parseSession(JSON.parse(web.source.replaceAll(original.sessionId, id)));
  const alias = copy(web.id.replaceAll("-", "").toLowerCase());
  const other = copy("Other");
  const later = copy("other");
  const base = await db.snapshot();
  const settings = { ...base.settings, volume: 23 };
  const backup = { ...base, settings: { ...settings, volume: 71 } };
  const raw = await openDB(name, 3);
  const key = "pitchlab-direction-v1";
  const state = async () => ({
    rows: await raw.getAll("sessions"),
    prefs: await raw.getAll("settings", "user"),
    archive: await raw.getAll("settings", key),
  });
  async function blocked(sessions: (typeof original)[]) {
    const before = await state();
    expect(await db.restore({ ...backup, sessions }).catch((e) => e.message)).toBe("conflict");
    expect(await state()).toEqual(before);
    expect(
      await db.importJSON({ schemaVersion: 1, exportVersion: 1, sessions }).catch((e) => e.message),
    ).toBe("conflict");
    expect(await state()).toEqual(before);
  }
  await db.configure(settings);
  await blocked([original, alias, later]);
  await db.save(original);
  await blocked([copy(web.id), later]);
  await blocked([other, alias, later]);
  const archive = `${encodeExchange([apple])}\r\n`;
  await raw.put("settings", archive, key);
  await blocked([alias, later]);
  await raw.delete("sessions", original.sessionId);
  await blocked([original, alias, later]);
  await blocked([alias, original, later]);
  await db.save(alias);
  await blocked([original, later]);
  await db.save(original);
  await blocked([later]);
  expect(JSON.parse(await db.export()).sessions).toEqual(expect.arrayContaining([original, alias]));
  await raw.delete("sessions", alias.sessionId);
  const valid = { ...backup, sessions: [original, other, later] };
  await db.restore(valid);
  await db.restore(valid);
  const restored = await state();
  expect(restored.rows).toEqual(expect.arrayContaining(valid.sessions));
  expect(restored.rows).toHaveLength(3);
  expect(restored.prefs).toEqual([backup.settings]);
  expect(restored.archive).toEqual([archive]);
  raw.close();
  await db.close();
});
