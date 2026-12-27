import { openDB, type DBSchema } from "idb";
import type { TrainingRecord as Session } from "./schema";
import { version } from "../../package.json";
import { z } from "zod";
import { defaults, parseRecord, type Settings, settingsSchema } from "./schema";
import { additions, parseBackup } from "./sync";
import {
  equivalent,
  identity,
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
// get() conflates absence with a stored undefined. Defer validation so review
// can still show local history and flag the damaged archive without rewriting it.
async function readArchive(store: { getAll(key: string): Promise<unknown[]> }) {
  const values = await store.getAll(exchangeKey);
  return {
    present: values.length > 0,
    text() {
      if (!values.length) return undefined;
      if (typeof values[0] !== "string") throw Error("conflict");
      return values[0];
    },
  };
}

function reviewedSessions(rows: Session[]) {
  const sessions: Session[] = [];
  for (const row of rows) {
    try {
      sessions.push(parseRecord(row));
    } catch {
      /* Keep corrupt rows intact, warn the user. */
    }
  }
  return sessions.sort((a, b) => b.startedAt.localeCompare(a.startedAt));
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
      return (await this.review()).data;
    },
    async review() {
      const connection = await db;
      // Read one consistent snapshot.
      const read = connection.transaction(["sessions", "settings"]);
      const [rows, prefs, saved] = await Promise.all([
        read.objectStore("sessions").getAll(),
        read.objectStore("settings").get("user"),
        readArchive(read.objectStore("settings")),
        read.done,
      ]);
      const settings = settingsSchema.parse(prefs ?? defaults);
      const sessions = reviewedSessions(rows);
      const shared: { exchanged?: ExchangeRow[]; exchangeError?: boolean } = {};
      if (saved.present) {
        try {
          const archive = saved.text();
          // Display stays available even when local sessions exceed the transfer cap.
          const visible = reconcileArchive(archive, rows) ?? archive;
          if (typeof visible !== "string") throw Error("invalid");
          shared.exchanged = decodeExchange(visible);
        } catch {
          shared.exchangeError = true;
        }
      }
      const skipped = rows.length - sessions.length;
      const data = { sessions, settings, skipped, ...shared };
      return {
        data,
        archivePresent: saved.present,
        async sessionsCurrent() {
          // A result delivered after its transaction retired cannot verify it.
          const tx = connection.transaction("sessions");
          const current = await Promise.race([tx.store.getAll(), tx.done]);
          await tx.done;
          if (!current || current.length !== rows.length) return false;
          // Verify exactly what can be exported. Skipped rows contribute
          // only their count. Legacy summaries are recomputed on both reads.
          return equivalent(sessions, reviewedSessions(current), true);
        },
        async originalArchive() {
          const current = (await readArchive(connection.transaction("settings").store)).text();
          if (typeof current !== "string" || current !== saved.text()) throw Error("archive");
          const bytes = new TextEncoder().encode(current);
          if (new TextDecoder("utf-8", { fatal: true, ignoreBOM: true }).decode(bytes) !== current)
            throw Error("archive");
          return bytes;
        },
        async removeReviewed(id?: string) {
          const tx = connection.transaction(["sessions", "settings"], "readwrite");
          const records = tx.objectStore("sessions");
          const store = tx.objectStore("settings");
          try {
            const current = await records.getAll();
            const archive = (await readArchive(store)).text();
            if (
              shared.exchangeError ||
              !equivalent(rows, current, true) ||
              archive !== saved.text()
            )
              throw Error("conflict");
            const identities = current.map((row) => identity(row.sessionId));
            if (new Set(identities).size !== current.length) throw Error("conflict");
            if (id === undefined) {
              if (skipped) throw Error("invalid");
              await records.clear();
              if (saved.present) await store.delete(exchangeKey);
            } else {
              const selected = current.find((row) => row.sessionId === id);
              if (!selected || !sessions.some((s) => s.sessionId === id)) throw Error("stale");
              const next = reconcileArchive(archive, [selected]);
              await records.delete(id);
              if (next !== undefined && typeof archive === "string") {
                const suffix = archive.slice(archive.lastIndexOf("}") + 1);
                await store.put(next + suffix, exchangeKey);
              }
            }
            await tx.done;
          } catch (error) {
            // An enqueue can throw synchronously after an earlier request succeeded.
            try {
              tx.abort();
            } catch {
              /* already finished */
            }
            await tx.done.catch(() => {});
            throw error;
          }
        },
      };
    },
    async directionSnapshot() {
      const tx = (await db).transaction(["sessions", "settings"]);
      const [records, saved] = await Promise.all([
        tx.objectStore("sessions").getAll(),
        readArchive(tx.objectStore("settings")),
        tx.done,
      ]);
      return exchangeState(records, saved.text());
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
          readArchive(store),
        ]);
        const current = exchangeState(records, saved.text());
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
      const pending: Promise<unknown>[] = [];
      try {
        const extra = additions((await records.getAll()).map(parseRecord), backup.sessions);
        const settings = tx.objectStore("settings");
        const reconciled = reconcileArchive((await readArchive(settings)).text(), extra);
        if (reconciled !== undefined) pending.push(settings.put(reconciled, exchangeKey));
        for (const session of extra) pending.push(records.add(session));
        if (applySettings) pending.push(settings.put(backup.settings, "user"));
        await Promise.all(pending);
        await tx.done;
      } catch (error) {
        try {
          tx.abort();
        } catch {
          /* already aborted */
        }
        // A synchronous enqueue failure can leave earlier requests rejecting on abort.
        await Promise.allSettled([...pending, tx.done]);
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
    async export() {
      // Independent of the UI snapshot. A delayed read must still match
      // storage when it arrives, even if another client sent no notification.
      const current = await this.review();
      if (!(await current.sessionsCurrent())) throw Error("stale");
      const { sessions, skipped } = current.data;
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
