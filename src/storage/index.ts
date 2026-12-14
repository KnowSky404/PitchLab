import { openDB, type DBSchema } from "idb";
import type { Session } from "../domain/training/session";
import { defaults, parseSession, type Settings, settingsSchema } from "./schema";
import { additions, parseBackup } from "./sync";
interface Database extends DBSchema {
  sessions: { value: Session; key: string };
  settings: { value: Settings; key: string };
}
export function repository(name = "pitchlab", blocked?: () => void) {
  const db = Promise.resolve().then(() =>
    openDB<Database>(name, 2, {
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
          sessions.push(parseSession(row));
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
      return parseBackup({ syncVersion: 1, schemaVersion: 1, sessions, settings });
    },
    async restore(input: unknown) {
      const backup = parseBackup(input);
      const tx = (await db).transaction(["sessions", "settings"], "readwrite");
      const records = tx.objectStore("sessions");
      try {
        const extra = additions((await records.getAll()).map(parseSession), backup.sessions);
        await Promise.all([
          ...extra.map((s) => records.add(s)),
          tx.objectStore("settings").put(backup.settings, "user"),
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
      await (await db).put("sessions", parseSession(session));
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
      return JSON.stringify(
        {
          exportVersion: 1,
          schemaVersion: 1,
          exportedAt: new Date().toISOString(),
          skipped,
          sessions,
        },
        null,
        2,
      );
    },
    async close() {
      (await db).close();
    },
  };
}
