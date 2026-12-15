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
  await reopened.remove();
  expect((await reopened.directionSnapshot()).rows).toEqual([]);
  await reopened.close();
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
  await db.remove(original.sessionId);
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
