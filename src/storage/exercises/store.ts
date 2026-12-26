import { openDB, type DBSchema, type IDBPObjectStore } from "idb";
import {
  backup,
  exerciseLimits,
  parseWire,
  readBackup,
  validator,
  type ExerciseContract,
} from "./format";

interface Exercises extends DBSchema {
  attempts: { key: string; value: string };
}
type Mode = "readonly" | "readwrite";
type Store<M extends Mode = Mode> = IDBPObjectStore<Exercises, ["attempts"], "attempts", M>;
type Entry = ReturnType<ReturnType<typeof validator>>;

// Review and confirmation use different connections. No user interaction or
// non-IDB asynchronous work occurs inside a transaction.
async function transaction<T, M extends Mode>(
  mode: M,
  work: (store: Store<M>) => Promise<T>,
  signal?: AbortSignal,
) {
  signal?.throwIfAborted();
  const db = await openDB<Exercises>("pitchlab-exercises", 1, {
    upgrade(connection) {
      connection.createObjectStore("attempts");
    },
  });
  try {
    signal?.throwIfAborted();
    const tx = db.transaction("attempts", mode);
    function abort() {
      try {
        tx.abort();
      } catch {
        /* Commit may have already completed. */
      }
    }
    signal?.addEventListener("abort", abort, { once: true });
    try {
      const store = tx.store;
      if (
        db.objectStoreNames.length !== 1 ||
        store.keyPath !== null ||
        store.autoIncrement ||
        store.indexNames.length
      )
        throw Error("unexpected database layout");
      const result = await work(store);
      await tx.done;
      return result;
    } catch (error) {
      try {
        tx.abort();
      } catch {
        /* A failed request can already have aborted. */
      }
      await tx.done.catch(() => {});
      throw error;
    } finally {
      signal?.removeEventListener("abort", abort);
    }
  } finally {
    db.close();
  }
}

function sameSnapshot(expected: Entry[], current: Entry[]) {
  if (
    expected.length !== current.length ||
    expected.some((entry, i) => entry.text !== current[i].text)
  )
    throw Error("stale review");
}

function additions(current: Entry[], incoming: Entry[]) {
  const index = new Map(current.map((entry) => [entry.row.attemptId, entry.text]));
  const extra = incoming.filter((entry) => {
    const existing = index.get(entry.row.attemptId);
    if (existing !== undefined && existing !== entry.text) throw Error("conflict");
    return existing === undefined;
  });
  // Every successful write must still permit one complete portable backup.
  backup([...current, ...extra].map((entry) => entry.row));
  return extra;
}

export function exerciseStore(contracts: readonly ExerciseContract[]) {
  const validate = validator(contracts);

  async function read(store: Store) {
    if ((await store.count()) > exerciseLimits.attempts) throw Error("exercise capacity");
    const entries: Entry[] = [];
    let length = 0;
    let cursor = await store.openCursor();
    while (cursor) {
      const { key, value } = cursor;
      if (typeof value !== "string") throw Error("invalid stored data");
      length += value.length;
      if (length > exerciseLimits.backupBytes) throw Error("invalid stored data");
      const entry = validate(parseWire(value, true));
      if (entry.row.attemptId !== key || value !== entry.text) throw Error("invalid stored data");
      entries.push(entry);
      cursor = await cursor.continue();
    }
    backup(entries.map((entry) => entry.row));
    return entries;
  }

  function change(
    expected: Entry[],
    work: (store: Store<"readwrite">) => Promise<void>,
    signal?: AbortSignal,
  ) {
    return transaction(
      "readwrite",
      async (store) => {
        sameSnapshot(expected, await read(store));
        signal?.throwIfAborted();
        await work(store);
      },
      signal,
    );
  }

  async function previewImport(file: Blob, expected?: Entry[], access?: AbortSignal) {
    access?.throwIfAborted();
    const raw = await readBackup(file);
    access?.throwIfAborted();
    const incoming = raw.map(validate);
    if (new Set(incoming.map((entry) => entry.row.attemptId)).size !== incoming.length)
      throw Error("duplicate attempt");
    const current = await transaction("readonly", read, access);
    if (expected) sameSnapshot(expected, current);
    const extra = additions(current, incoming);
    return Object.freeze({
      additions: extra.length,
      duplicates: incoming.length - extra.length,
      async confirm(signal?: AbortSignal) {
        await change(
          current,
          async (store) => {
            for (const entry of extra) await store.add(entry.text, entry.row.attemptId);
          },
          signal,
        );
        return extra.length;
      },
    });
  }

  return {
    async review(access?: AbortSignal) {
      const entries = await transaction("readonly", read, access);
      const attempts = Object.freeze(
        entries.map(({ row, summary }) => Object.freeze({ row, summary })),
      );
      return Object.freeze({
        attempts,
        exportAll: () => backup(entries.map((entry) => entry.row)),
        exportSelected(ids: readonly string[]) {
          if (!ids.length || ids.length > entries.length || new Set(ids).size !== ids.length)
            throw Error("invalid selection");
          const selected = new Set(ids);
          const rows = entries.filter((entry) => selected.has(entry.row.attemptId));
          if (rows.length !== ids.length) throw Error("unknown attempt");
          return backup(rows.map((entry) => entry.row));
        },
        async verify(access?: AbortSignal) {
          sameSnapshot(entries, await transaction("readonly", read, access));
        },
        previewImport: (file: Blob, signal?: AbortSignal) => previewImport(file, entries, signal),
        previewSave(input: unknown) {
          const entry = validate(input);
          const present = additions(entries, [entry]).length === 0;
          let consumed = false;
          return Object.freeze({
            present,
            async confirm(signal: AbortSignal) {
              if (consumed || present) throw Error("Unavailable save");
              consumed = true;
              await change(
                entries,
                async (store) => {
                  await store.add(entry.text, entry.row.attemptId);
                },
                signal,
              );
            },
          });
        },
        async deleteReviewed(id: string, signal?: AbortSignal) {
          if (!entries.some((entry) => entry.row.attemptId === id)) throw Error("unknown attempt");
          await change(
            entries,
            async (store) => {
              await store.delete(id);
            },
            signal,
          );
        },
        async clearReviewed(signal?: AbortSignal) {
          await change(
            entries,
            async (store) => {
              await store.clear();
            },
            signal,
          );
        },
      });
    },
    previewImport: (file: Blob) => previewImport(file),
    async save(input: unknown) {
      const entry = validate(input);
      await transaction("readwrite", async (store) => {
        if (!additions(await read(store), [entry]).length) throw Error("duplicate attempt");
        await store.add(entry.text, entry.row.attemptId);
      });
    },
  };
}
