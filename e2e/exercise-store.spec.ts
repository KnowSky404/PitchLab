import { execFileSync } from "node:child_process";
import { expect, test, type Page } from "@playwright/test";

// Only a test script imports these modules. Real routes must never open this database.
const source = () =>
  execFileSync("bun", ["build", "tests/fixtures/exercises.ts", "--target=browser"], {
    encoding: "utf8",
  });
type Fixture = typeof import("../tests/fixtures/exercises");

async function history(page: Page) {
  await page.goto("/history");
  await expect(page.getByRole("heading", { name: "训练记录", exact: true })).toBeVisible();
  await expect(page.getByText("暂无训练记录")).toBeVisible();
}

test("separate local exercise restore, repeat import and rollback through a legacy reload", async ({
  page,
}) => {
  const external: string[] = [];
  page.on("request", (req) => {
    if (
      new URL(req.url()).protocol.startsWith("http") &&
      new URL(req.url()).hostname !== "127.0.0.1"
    )
      external.push(req.url());
  });
  await page.addInitScript(() => {
    const open = IDBFactory.prototype.open;
    IDBFactory.prototype.open = function (name, version) {
      if (name === "pitchlab-exercises") document.body.dataset.exercises = "opened";
      return open.call(this, name, version);
    };
  });
  await history(page);
  const body = page.locator("body");
  await expect(body).not.toHaveAttribute("data-exercises", "opened");
  const code = source();
  const before = await page.evaluate(async (code) => {
    const url = URL.createObjectURL(new Blob([code], { type: "text/javascript" }));
    const { fixtureAttempt, fixtureStore }: Fixture = await import(url);
    URL.revokeObjectURL(url);
    const db = fixtureStore();
    const a = fixtureAttempt(1),
      b = fixtureAttempt(2);
    await db.save(a);
    await db.save(b);
    const stored = await db.review();
    const all = stored.exportAll();
    const selected = stored.exportSelected([b.attemptId]);
    await stored.deleteReviewed(b.attemptId);
    const preview = await db.previewImport(new File([all], "exercises.json"));
    const count = (await db.review()).attempts.length;
    const added = await preview.confirm();
    const repeat = await db.previewImport(new Blob([all]));
    return {
      count,
      added,
      duplicates: preview.duplicates,
      repeated: await repeat.confirm(),
      selected,
    };
  }, code);
  expect(before).toMatchObject({ count: 1, added: 1, duplicates: 1, repeated: 0 });
  await expect(body).toHaveAttribute("data-exercises", "opened");
  await history(page);
  await expect(body).not.toHaveAttribute("data-exercises", "opened");
  const after = await page.evaluate(
    async ({ code, selected }) => {
      const url = URL.createObjectURL(new Blob([code], { type: "text/javascript" }));
      const { fixtureStore }: Fixture = await import(url);
      URL.revokeObjectURL(url);
      const db = fixtureStore();
      const review = await db.review();
      await review.clearReviewed();
      const cleared = (await db.review()).attempts.length;
      await (await db.previewImport(new Blob([selected]))).confirm();
      const [only] = (await db.review()).attempts;
      return {
        before: review.attempts.length,
        cleared,
        id: only.row.attemptId,
        summary: only.summary,
      };
    },
    { code, selected: before.selected },
  );
  expect(after).toEqual({
    before: 2,
    cleared: 0,
    id: JSON.parse(before.selected).attempts[0].attemptId,
    summary: { correct: 1, total: 2, uniformChance: 0.5 },
  });
  expect(external).toEqual([]);
});

test("quota, abort and stale confirmations leave native IndexedDB intact", async ({ page }) => {
  await history(page);
  const result = await page.evaluate(async (code) => {
    const url = URL.createObjectURL(new Blob([code], { type: "text/javascript" }));
    const { fixtureStore, fixtureAttempt }: Fixture = await import(url);
    URL.revokeObjectURL(url);
    const db = fixtureStore();
    const a = fixtureAttempt(1),
      b = fixtureAttempt(2),
      c = fixtureAttempt(3);
    const incoming = new Blob([
      JSON.stringify({
        format: "pitchlab-exercises",
        version: 1,
        exportedAt: a.endedAt,
        attempts: [a, b],
      }),
    ]);
    const pending = await db.previewImport(incoming);
    const errors: string[] = [];
    const counts: number[] = [];
    for (const cause of ["quota", "abort"]) {
      const original = IDBObjectStore.prototype.add;
      let writes = 0;
      IDBObjectStore.prototype.add = function (value, key) {
        if (this.name === "attempts" && ++writes === 2) {
          if (cause === "abort") this.transaction.abort();
          else throw new DOMException("full", "QuotaExceededError");
        }
        return original.call(this, value, key);
      };
      try {
        await pending.confirm();
      } catch {
        if (writes === 2) errors.push(cause);
      } finally {
        IDBObjectStore.prototype.add = original;
      }
      counts.push((await db.review()).attempts.length);
    }
    const old = await db.review();
    await fixtureStore().save(c);
    try {
      await pending.confirm();
    } catch {
      errors.push("stale import");
    }
    try {
      await old.clearReviewed();
    } catch {
      errors.push("stale clear");
    }
    const left = (await db.review()).attempts;
    const retry = await db.previewImport(incoming);
    return {
      counts,
      errors,
      left: left.map((e) => e.row.attemptId),
      expected: c.attemptId,
      restored: await retry.confirm(),
    };
  }, source());
  expect(result.counts).toEqual([0, 0]);
  expect(result.errors).toEqual(["quota", "abort", "stale import", "stale clear"]);
  expect(result.left).toEqual([result.expected]);
  expect(result.restored).toBe(2);
});
