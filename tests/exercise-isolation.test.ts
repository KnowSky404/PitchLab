import "fake-indexeddb/auto";
import { expect, test } from "bun:test";
import { readFileSync } from "node:fs";
import { deleteDB, openDB } from "idb";
import { begin, measure, parseVocal, type Config } from "../src/domain/vocal/session";
import { repository } from "../src/storage";
import { decodeExchange, encodeExchange } from "../src/storage/exchange";
import { defaults, parseSession } from "../src/storage/schema";
import { parseBackup } from "../src/storage/sync";
import { fixtureAttempt, fixtureStore } from "./fixtures/exercises";

function vocal() {
  const config: Config = {
    kind: "matching",
    feedback: "guided",
    minHz: 440,
    maxHz: 440,
    targets: [440],
    source: "fixed",
    holdMs: 1000,
    tolerance: 25,
  };
  const start = begin(
    config,
    "synthetic-vocal",
    new Date(0).toISOString(),
    35,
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
  const frames = Array.from({ length: 125 }, (_, i): [number, number] => [i * 40, 440]);
  return parseVocal({
    ...start,
    trials: [measure(config, "synthetic-vocal-1", 440, frames, true)],
    status: "completed",
    durationMs: 6500,
    endedAt: new Date(6500).toISOString(),
  });
}

const exchange = readFileSync(
  new URL("../shared/test-vectors/direction-exchange-v1.txt", import.meta.url),
  "utf8",
).trimEnd();
const [, web] = decodeExchange(exchange);
const direction = parseSession(JSON.parse(web.source));

for (const version of [1, 2]) {
  test(`exercise operations never open legacy v${version}, including rollback and separate restore`, async () => {
    const legacy = repository();
    await legacy.save(direction);
    if (version === 2) await legacy.save(vocal());
    await legacy.configure({ ...defaults, theme: "dark", volume: 37 });
    await legacy.confirmDirection(
      encodeExchange([web]),
      exchange,
      true,
      new AbortController().signal,
    );
    const prior = await legacy.snapshot();
    const original = await (await legacy.review()).originalArchive();
    const exported = JSON.parse(await legacy.export());
    expect(exported.exportVersion).toBe(version);
    if (version === 2)
      expect(
        exported.sessions.find((s: { schemaVersion: number }) => s.schemaVersion === 2).trials[0]
          .trace,
      ).toHaveLength(125);
    await legacy.close();
    const opens: string[] = [];
    const open = IDBFactory.prototype.open;
    const exercises = fixtureStore();
    const row = fixtureAttempt(1);
    let backup: string;
    IDBFactory.prototype.open = function (name, ver) {
      opens.push(name);
      return open.call(this, name, ver);
    };
    try {
      await exercises.save(row);
      const review = await exercises.review();
      backup = review.exportAll();
      for (const text of [JSON.stringify(exported), JSON.stringify(prior), exchange])
        await expect(exercises.previewImport(new Blob([text]))).rejects.toThrow();
      await review.deleteReviewed(row.attemptId);
      await (await exercises.previewImport(new Blob([backup]))).confirm();
      await (await exercises.review()).clearReviewed();
      await exercises.save(row);
    } finally {
      IDBFactory.prototype.open = open;
    }
    expect(new Set(opens)).toEqual(new Set(["pitchlab-exercises"]));
    const reopened = repository();
    expect(await reopened.snapshot()).toEqual(prior);
    expect(await (await reopened.review()).originalArchive()).toEqual(original);
    expect(encodeExchange((await reopened.directionSnapshot()).rows)).toBe(exchange);
    expect(() => parseBackup(JSON.parse(backup))).toThrow();
    expect(() => decodeExchange(backup)).toThrow();
    await expect(reopened.importJSON(JSON.parse(backup))).rejects.toThrow();
    await (await reopened.review()).removeReviewed();
    await reopened.importJSON(exported);
    await reopened.restore(prior);
    expect(await reopened.snapshot()).toEqual(prior);
    await reopened.close();
    expect((await fixtureStore().review()).attempts[0].row).toEqual(row);
    const raw = await openDB("pitchlab", 3);
    expect([...raw.objectStoreNames]).toEqual(["sessions", "settings"]);
    raw.close();
    await deleteDB("pitchlab");
    await deleteDB("pitchlab-exercises");
  });
}
