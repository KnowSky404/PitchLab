import { openDB, type DBSchema } from "idb";
import type { TrainingRecord as Session } from "./schema";
import { version } from "../../package.json";
import { z } from "zod";
import { defaults, parseRecord, type Settings, settingsSchema } from "./schema";
import { additions, parseBackup } from "./sync";
interface Database extends DBSchema {
  sessions: { value: Session; key: string };
  settings: { value: Settings; key: string };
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
      const [rows, prefs] = await Promise.all([
        connection.getAll("sessions"),
        connection.get("settings", "user"),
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
      return { sessions, settings, skipped: rows.length - sessions.length };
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
        await Promise.all([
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
      if (id === undefined) await connection.clear("sessions");
      else await connection.delete("sessions", id);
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
