import { openDB, type DBSchema } from "idb";
import type { TrainingRecord as Session } from "./schema";
import { version } from "../../package.json";
import { z } from "zod";
import { defaults, parseRecord, type Settings, settingsSchema } from "./schema";
import { additions, parseBackup } from "./sync";
import {
  reconcileArchive,
  decodeExchange,
  encodeExchange,
  exchangeState,
  type ExchangeRow,
} from "./exchange";
// An independent key keeps the v3 stores readable to older clients. Existing
// preferences and sync always use "user". Never put summaries in sessions.
const exchangeKey = "pitchlab-direction-v1";
interface Database extends DBSchema {
  sessions: { value: Session; key: string };
  settings: { value: Settings | string; key: string };
}
export function repository(name = "pitchlab", blocked?: () => void) {
  const db = Promise.resolve().then(() =>
    openDB<Database>(name, 3, {
      upgrade(database, old) {
        if (old < 1) database.createObjectStore("sessions", { keyPath: "sessionId" });
        if (old < 2) database.createObjectStore("settings");
      },
      blocked,
      blocking() {
        void db.then((connection) => connection.close());
      },
    }),
  );
  return {
    async load() {
      const connection = await db;
      const [rows, prefs, archive] = await Promise.all([
        connection.getAll("sessions"),
        connection.get("settings", "user"),
        connection.get("settings", exchangeKey),
      ]);
      const settings = settingsSchema.parse(prefs ?? defaults);
      const sessions: Session[] = [];
      for (const row of rows) {
        try {
          sessions.push(parseRecord(row));
        } catch {
          /* Keep corrupt rows intact, warn the user. */
        }
      }
      sessions.sort((a, b) => b.startedAt.localeCompare(a.startedAt));
      const shared: { exchanged?: ExchangeRow[]; exchangeError?: boolean } = {};
      if (archive !== undefined) {
        try {
          // Display stays available even when local sessions exceed the transfer cap.
          const visible = reconcileArchive(archive, rows) ?? archive;
          if (typeof visible !== "string") throw Error("invalid");
          shared.exchanged = decodeExchange(visible);
        } catch {
          shared.exchangeError = true;
        }
      }
      return { sessions, settings, skipped: rows.length - sessions.length, ...shared };
    },
    async directionSnapshot() {
      const tx = (await db).transaction(["sessions", "settings"]);
      const [records, saved] = await Promise.all([
        tx.objectStore("sessions").getAll(),
        tx.objectStore("settings").get(exchangeKey),
      ]);
      return exchangeState(records, saved);
    },
    async confirmDirection(
      expected: string,
      incoming: string,
      download: boolean,
      signal: AbortSignal,
    ) {
      const remote = decodeExchange(incoming);
      const tx = (await db).transaction(["sessions", "settings"], "readwrite");
      const cancel = () => {
        try {
          tx.abort();
        } catch {
          /* already committed */
        }
      };
      signal.addEventListener("abort", cancel, { once: true });
      try {
        signal.throwIfAborted();
        const store = tx.objectStore("settings");
        const [records, saved] = await Promise.all([
          tx.objectStore("sessions").getAll(),
          store.get(exchangeKey),
        ]);
        const current = exchangeState(records, saved);
        if (encodeExchange(current.rows) !== expected) throw Error("conflict");
        const merged = current.union(remote);
        encodeExchange(merged);
        const additions = merged.slice(current.rows.length);
        signal.throwIfAborted();
        if (download && additions.length)
          await store.put(encodeExchange([...current.imported, ...additions]), exchangeKey);
        await tx.done;
      } catch (error) {
        cancel();
        await tx.done.catch(() => {});
        throw error;
      } finally {
        signal.removeEventListener("abort", cancel);
      }
    },
    async snapshot() {
      const { sessions, settings, skipped } = await this.load();
      if (skipped) throw Error("invalid");
      const v = sessions.some((s) => s.schemaVersion === 2) ? 2 : 1;
      return parseBackup({ syncVersion: v, schemaVersion: v, sessions, settings });
    },
    async importJSON(input: unknown) {
      const data = z
        .object({
          exportVersion: z.literal([1, 2]),
          schemaVersion: z.literal([1, 2]),
          sessions: z.array(z.unknown()),
        })
        .parse(input);
      return this.restore(
        {
          syncVersion: data.exportVersion,
          schemaVersion: data.schemaVersion,
          sessions: data.sessions,
          settings: defaults,
        },
        false,
      );
    },
    async restore(input: unknown, applySettings = true) {
      const backup = parseBackup(input);
      const tx = (await db).transaction(["sessions", "settings"], "readwrite");
      const records = tx.objectStore("sessions");
      try {
        const extra = additions((await records.getAll()).map(parseRecord), backup.sessions);
        const settings = tx.objectStore("settings");
        const reconciled = reconcileArchive(await settings.get(exchangeKey), extra);
        await Promise.all([
          reconciled !== undefined && settings.put(reconciled, exchangeKey),
          ...extra.map((s) => records.add(s)),
          applySettings && tx.objectStore("settings").put(backup.settings, "user"),
        ]);
        await tx.done;
      } catch (error) {
        try {
          tx.abort();
        } catch {
          /* already aborted */
        }
        await tx.done.catch(() => {});
        throw error;
      }
    },
    async save(session: Session) {
      const parsed = parseRecord(session);
      const connection = await db;
      if (parsed.module === "direction") await connection.put("sessions", parsed);
      else {
        const tx = connection.transaction("sessions", "readwrite");
        const old = await tx.store.get(parsed.sessionId);
        if (
          old &&
          (old.module !== parsed.module ||
            old.status !== "incomplete" ||
            old.startedAt !== parsed.startedAt ||
            old.trials.length > parsed.trials.length)
        )
          throw Error("conflict");
        await tx.store.put(parsed);
        await tx.done;
      }
    },
    async configure(value: Settings) {
      await (await db).put("settings", settingsSchema.parse(value), "user");
    },
    async remove(id?: string) {
      const connection = await db;
      if (id === undefined) {
        const tx = connection.transaction(["sessions", "settings"], "readwrite");
        await Promise.all([
          tx.objectStore("sessions").clear(),
          tx.objectStore("settings").delete(exchangeKey),
          tx.done,
        ]);
      } else {
        const tx = connection.transaction(["sessions", "settings"], "readwrite");
        const sessions = tx.objectStore("sessions");
        const settings = tx.objectStore("settings");
        const [row, archive] = await Promise.all([sessions.get(id), settings.get(exchangeKey)]);
        const reconciled = reconcileArchive(archive, row ? [row] : [], true);
        await Promise.all([
          sessions.delete(id),
          reconciled !== undefined && settings.put(reconciled, exchangeKey),
          tx.done,
        ]);
      }
    },
    async export() {
      const { sessions, skipped } = await this.load();
      return exportJSON(sessions, skipped);
    },
    async close() {
      (await db).close();
    },
  };
}

export function exportJSON(sessions: Session[], skipped = 0) {
  const v = sessions.some((s) => s.schemaVersion === 2) ? 2 : 1;
  return JSON.stringify(
    {
      exportVersion: v,
      schemaVersion: v,
      appVersion: version,
      exportedAt: new Date().toISOString(),
      skipped,
      sessions,
    },
    null,
    2,
  );
}
