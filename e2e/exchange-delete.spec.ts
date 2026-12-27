import { test, expect, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
import { round } from "../tests/practice-fixture";
const archive = readFileSync("shared/test-vectors/direction-exchange-v1.txt", "utf8").trimEnd();
const [apple, web] = JSON.parse(archive).entries;
const local = JSON.parse(web.source);
const key = "pitchlab-direction-v1";
const invalid = archive.slice(0, -1);
async function database(page: Page, seed?: { raw?: unknown; row?: typeof local }) {
  return page.evaluate(
    async ({ key, seed }) => {
      const db = await new Promise<IDBDatabase>((resolve, reject) => {
        const open = indexedDB.open("pitchlab", 3);
        open.onsuccess = () => resolve(open.result);
        open.onerror = () => reject(open.error);
      });
      const tx = db.transaction(["sessions", "settings"], seed ? "readwrite" : "readonly");
      const rows = tx.objectStore("sessions"),
        kv = tx.objectStore("settings");
      if (seed) {
        if (seed.row) rows.put(seed.row);
        if (Object.hasOwn(seed, "raw")) kv.put(seed.raw, key);
      }
      const all = rows.getAll(),
        raw = kv.get(key);
      await new Promise<void>((resolve, reject) => {
        tx.oncomplete = () => resolve();
        tx.onabort = () => reject(tx.error);
      });
      db.close();
      return { rows: all.result, raw: raw.result };
    },
    { key, seed },
  );
}
async function open(page: Page, raw: string, row = local) {
  await page.goto("/history");
  await page.getByRole("heading", { name: "训练记录" }).waitFor();
  await database(page, { raw, row });
  await page.reload();
  await page.locator("summary").click();
}
async function remove(page: Page) {
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "删除记录" }).click();
}
async function clear(page: Page) {
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "清空训练记录" }).click();
}
async function download(page: Page, name: string) {
  const file = page.waitForEvent("download");
  await page.getByRole("button", { name, exact: true }).click();
  return readFileSync(await (await file).path());
}
async function unchanged(page: Page, raw = archive, row = local) {
  await expect(page.getByText(/删除未完成/)).toBeVisible();
  expect(await database(page)).toEqual({ rows: [row], raw });
  await page.reload();
  expect(await database(page)).toEqual({ rows: [row], raw });
}

test("damaged shared archive blocks both deletes and has a separate exact private download", async ({
  page,
}) => {
  const raw = "\uFEFF" + invalid + "\r\n";
  await open(page, raw);
  await remove(page);
  await unchanged(page, raw);
  await page.goto("/settings");
  await clear(page);
  await unchanged(page, raw);
  expect(await download(page, "下载跨平台原件")).toEqual(Buffer.from(raw));
  const backup = JSON.parse((await download(page, "导出 JSON")).toString());
  expect(backup.sessions).toEqual([local]);
  expect(backup).not.toHaveProperty("entries");
  expect(await database(page)).toEqual({ rows: [local], raw });
});

test("different source and stale selected record cannot be deleted", async ({ page }) => {
  const changed = { ...local, durationMs: local.durationMs + 1 };
  await open(page, archive, changed);
  await remove(page);
  await unchanged(page, archive, changed);
  const unrelated = JSON.stringify({ ...JSON.parse(archive), entries: [apple] });
  await open(page, unrelated);
  await database(page, { raw: unrelated, row: changed });
  await remove(page);
  await unchanged(page, unrelated, changed);
});

test("stale clear cannot erase newly received archive bytes", async ({ page }) => {
  await open(page, archive);
  await page.goto("/settings");
  await page.getByRole("button", { name: "下载跨平台原件" }).waitFor();
  const raw = archive + "\n";
  await database(page, { raw, row: local });
  await clear(page);
  await unchanged(page, raw);
});

for (const failure of [
  "enqueue",
  "abort-after-local",
  "abort-after-archive",
  "abort-clear",
] as const) {
  test(`both stores survive ${failure}`, async ({ page }) => {
    await open(page, archive);
    if (failure === "abort-clear") await page.goto("/settings");
    await page.evaluate(
      ({ failure, key }) => {
        const store = IDBObjectStore.prototype;
        const put = store.put,
          del = store.delete;
        store.put = function (value, ...keys) {
          if (this.name !== "settings" || keys[0] !== key) return put.call(this, value, ...keys);
          if (failure === "enqueue") throw new DOMException("synthetic", "QuotaExceededError");
          const req = put.call(this, value, ...keys);
          if (failure === "abort-after-archive")
            req.addEventListener("success", () => this.transaction.abort());
          return req;
        };
        store.delete = function (id) {
          const req = del.call(this, id);
          if (
            (failure === "abort-after-local" && this.name === "sessions") ||
            (failure === "abort-clear" && this.name === "settings" && id === key)
          )
            req.addEventListener("success", () => this.transaction.abort());
          return req;
        };
      },
      { failure, key },
    );
    if (failure === "abort-clear") await clear(page);
    else await remove(page);
    await unchanged(page);
  });
}

test("commit survives a later failed list read with a distinct warning", async ({ page }) => {
  await open(page, archive);
  await page.evaluate(() => {
    const store = IDBObjectStore.prototype,
      getAll = store.getAll;
    store.getAll = function (...args) {
      if (this.name === "sessions" && this.transaction.mode === "readonly")
        throw Error("synthetic");
      return getAll.apply(this, args);
    };
  });
  await remove(page);
  await expect(page.getByText(/删除已提交，但列表刷新失败/)).toBeVisible();
  await expect(page.getByText(/删除未完成/)).toHaveCount(0);
  await page.reload();
  await expect(page.locator("summary")).toHaveCount(0);
  expect(JSON.parse((await database(page)).raw).entries).toEqual([apple]);
});
test("identical duplicate removed together; unrelated source preserved; explicit Web restore once", async ({
  page,
}) => {
  await open(page, archive);
  await remove(page);
  await expect(page.locator("summary")).toHaveCount(0);
  expect(JSON.parse((await database(page)).raw).entries).toEqual([apple]);
  for (let i = 0; i < 2; i++) {
    await page.reload();
    page.once("dialog", (d) => d.accept());
    await page.getByLabel("导入 JSON").setInputFiles({
      name: "synthetic.json",
      mimeType: "application/json",
      buffer: Buffer.from(
        JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [local] }),
      ),
    });
    await expect(page.getByText("导入完成")).toBeVisible();
    expect((await database(page)).rows).toEqual([local]);
  }
});

test("two owner downloads restore once in clean storage through explicit local and mocked previews", async ({
  page,
  browser,
  baseURL,
}) => {
  const raw = archive + "\r\n";
  await open(page, raw);
  await page.goto("/settings");
  const original = await download(page, "下载跨平台原件");
  expect(original).toEqual(Buffer.from(raw));
  const backup = await download(page, "导出 JSON");
  const fresh = await browser.newContext({ baseURL, locale: "zh-CN" });
  try {
    const copy = await fresh.newPage();
    copy.on("dialog", (d) => d.accept());
    // No connection to a provider. Replay the bytes in memory on the existing read-only preview path.
    await copy.route("https://**/*", (route) => {
      if (
        route.request().url() !== "https://dav.example.invalid/pitchlab-direction.json" ||
        route.request().method() !== "GET"
      )
        return route.abort();
      return route.fulfill({
        body: original,
        contentType: "application/json",
        headers: {
          "access-control-allow-origin": "*",
          "access-control-expose-headers": "ETag",
          etag: '"1"',
        },
      });
    });
    for (const pass of [1, 2]) {
      await copy.goto("/history");
      await copy
        .getByLabel("导入 JSON")
        .setInputFiles({ name: "synthetic.json", mimeType: "application/json", buffer: backup });
      await expect(copy.getByText("导入完成")).toBeVisible();
      await copy.goto("/settings");
      await copy.getByLabel("与 Apple 交换音高辨别记录").check();
      await copy.getByRole("combobox", { name: "服务" }).selectOption("dav");
      await copy.getByLabel("WebDAV URL").fill("https://dav.example.invalid/");
      await copy.getByLabel("用户名").fill("fixture");
      await copy.getByLabel("应用密码").fill("synthetic");
      await copy.getByRole("button", { name: "预览下载" }).click();
      await expect(copy.locator("output")).toContainText(pass === 1 ? "已保存" : "没有待添加");
      await copy.reload();
      const restored = await database(copy);
      expect(restored.rows).toEqual([local]);
      expect(JSON.parse(restored.raw).entries).toEqual([apple]);
    }
    expect(await database(page)).toEqual({ rows: [local], raw });
  } finally {
    await fresh.close();
  }
});

for (const failure of ["undefined", "non-string", "abort"] as const) {
  test(`first exchange preserves both stores on ${failure} during confirmation`, async ({
    page,
  }) => {
    await page.goto("/settings");
    await page.getByLabel("与 Apple 交换音高辨别记录").waitFor();
    await database(page, { row: local });
    if (failure === "abort") {
      await page.evaluate((key) => {
        const put = IDBObjectStore.prototype.put;
        IDBObjectStore.prototype.put = function (value, ...keys) {
          const result = put.call(this, value, ...keys);
          if (this.name === "settings" && keys[0] === key)
            result.addEventListener("success", () => {
              this.transaction.abort();
              document.body.dataset.exchangeAborted = "yes";
            });
          return result;
        };
      }, key);
    }
    let reads = 0;
    page.on("dialog", (d) => d.accept());
    await page.route("https://**/*", async (route) => {
      if (
        route.request().url() !== "https://dav.example.invalid/pitchlab-direction.json" ||
        route.request().method() !== "GET"
      )
        return route.abort();
      if (++reads === 2 && failure !== "abort") {
        // The second read follows the user's confirmation, before the local transaction.
        await database(page, { raw: failure === "undefined" ? undefined : { damaged: true } });
      }
      return route.fulfill({
        body: archive,
        contentType: "application/json",
        headers: {
          "access-control-allow-origin": "*",
          "access-control-expose-headers": "ETag",
          etag: '"1"',
        },
      });
    });
    await page.getByLabel("与 Apple 交换音高辨别记录").check();
    await page.getByRole("combobox", { name: "服务" }).selectOption("dav");
    await page.getByLabel("WebDAV URL").fill("https://dav.example.invalid/");
    await page.getByLabel("用户名").fill("fixture");
    await page.getByLabel("应用密码").fill("synthetic");
    await page.getByRole("button", { name: "预览下载" }).click();
    await expect(page.locator("output")).toContainText(
      failure === "abort" ? "同步失败" : "记录冲突",
    );
    expect(reads).toBe(2);
    if (failure === "abort")
      await expect(page.locator("body")).toHaveAttribute("data-exchange-aborted", "yes");
    await page.reload();
    await page.getByLabel("与 Apple 交换音高辨别记录").waitFor();
    await expect(page.getByRole("button", { name: "下载跨平台原件" })).toHaveCount(
      failure === "abort" ? 0 : 1,
    );
    expect(await database(page)).toEqual({
      rows: [local],
      raw: failure === "non-string" ? { damaged: true } : undefined,
    });
  });
}

test("UUID aliases block the whole Web import across reload without a shared archive", async ({
  page,
}) => {
  const copy = (id: string) => JSON.parse(web.source.replaceAll(local.sessionId, id));
  const alias = copy(local.sessionId.replaceAll("-", "").toLowerCase());
  const other = copy("unrelated");
  const later = copy("later");
  await page.goto("/history");
  await page.getByLabel("导入 JSON").waitFor();
  await database(page, { row: local });
  for (const sessions of [
    [other, alias, later],
    [local, alias, later],
  ]) {
    await page.reload();
    page.once("dialog", (d) => d.accept());
    await page.getByLabel("导入 JSON").setInputFiles({
      name: "synthetic.json",
      mimeType: "application/json",
      buffer: Buffer.from(JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions })),
    });
    await expect(page.getByText(/导入失败/)).toBeVisible();
    await page.reload();
    await expect(page.locator("summary")).toHaveCount(1);
    expect(await database(page)).toEqual({ rows: [local], raw: undefined });
  }
  await page.locator("summary").click();
  await remove(page);
  await expect(page.getByText("暂无训练记录", { exact: true })).toBeVisible();
});

for (const fault of ["enqueue", "abort"]) {
  test(`Web import with shared promotion rolls back on second insert ${fault} and retries explicitly`, async ({
    page,
  }) => {
    const en = fault === "abort";
    if (en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "en"));
    const existing = { ...round(1, 8), appVersion: "00.05.0" };
    const assessment = round(2, 20, 1200, 35, "assessment");
    const partial = {
      ...assessment,
      appVersion: "0.5.0-beta.1",
      status: "incomplete",
      endedAt: null,
      trials: assessment.trials.slice(0, 3),
      summary: { ...assessment.summary, answered: 3, valid: 3, correct: 3, omissions: 17 },
    };
    const errors: string[] = [];
    page.on("pageerror", (e) => errors.push(e.message));
    await page.goto("/history");
    const input = page.getByLabel(en ? "Import JSON" : "导入 JSON");
    await input.waitFor();
    const before = await database(page, { row: existing, raw: archive });
    await page.reload();
    const merge = async (confirm: boolean) => {
      page.once("dialog", (d) => (confirm ? d.accept() : d.dismiss()));
      await input.setInputFiles({
        name: "synthetic.json",
        mimeType: "application/json",
        buffer: Buffer.from(
          JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [local, partial] }),
        ),
      });
    };
    await merge(false);
    expect(await database(page)).toEqual(before);
    await page.evaluate((fault) => {
      const add = IDBObjectStore.prototype.add;
      let n = 0;
      IDBObjectStore.prototype.add = function (value, ...args) {
        if (this.name !== "sessions" || ++n !== 2) return add.call(this, value, ...args);
        IDBObjectStore.prototype.add = add;
        document.body.dataset.secondInsert = fault;
        if (fault === "enqueue") throw new DOMException("synthetic", "QuotaExceededError");
        const request = add.call(this, value, ...args);
        request.addEventListener("success", () => this.transaction.abort());
        return request;
      };
    }, fault);
    await merge(true);
    await expect(page.locator(".exports [role=status]")).toContainText(
      en ? "Import failed" : "导入失败",
    );
    await expect(page.locator("body")).toHaveAttribute("data-second-insert", fault);
    expect(await database(page)).toEqual(before);
    expect(errors).toEqual([]);
    await page.reload();
    expect(await database(page)).toEqual(before);
    await merge(true);
    await expect(page.locator(".exports [role=status]")).toHaveText(
      en ? "Import complete" : "导入完成",
    );
    await page.reload();
    const backup = JSON.parse(
      (await download(page, en ? "Selected JSON" : "所选 JSON")).toString(),
    );
    expect(backup.sessions).toEqual([local, partial, existing]);
    expect((await database(page)).raw).toEqual(
      JSON.stringify({ ...JSON.parse(archive), entries: [apple] }),
    );
    expect(errors).toEqual([]);
  });
}
