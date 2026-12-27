import { readFileSync } from "node:fs";
import { expect, type Page, test } from "@playwright/test";
import { round } from "../tests/practice-fixture";
import { capture, muteAndObserve } from "./mutedListening";

const archive = readFileSync("shared/test-vectors/direction-exchange-v1.txt", "utf8").trimEnd();
const first = round(1, 8);
const second = round(2, 9);
const status = (page: Page) => page.locator(".sync output");
const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const link = (page: Page, name: string) => page.getByRole("link", { name, exact: true });

async function setup(page: Page, shared = false, zh = false) {
  await muteAndObserve(page);
  if (zh) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.setViewportSize({ width: 320, height: 460 });
  let reads = 0;
  await page.route("https://**/*", (route) => {
    const req = route.request();
    const file = shared ? "pitchlab-direction.json" : "pitchlab.json";
    if (req.method() !== "GET" || req.url() !== `https://dav.example.invalid/${file}`)
      return route.abort();
    reads++;
    return route.fulfill({
      headers: {
        "access-control-allow-origin": "*",
        "access-control-expose-headers": "ETag",
        etag: '"one"',
      },
      contentType: "application/json",
      body: shared
        ? archive
        : JSON.stringify({
            syncVersion: 1,
            schemaVersion: 1,
            sessions: [first],
            settings: { volume: 35, theme: "system", difficulty: 1200, solfege: true, target: 89 },
          }),
    });
  });
  await page.goto("/settings");
  if (shared) await page.locator(".exchange-option input").check();
  await page.getByRole("combobox", { name: zh ? "服务" : "Provider" }).selectOption("dav");
  await page.getByLabel("WebDAV URL").fill("https://dav.example.invalid/");
  await page.getByLabel(zh ? "用户名" : "Username").fill("sample");
  const secret = page.getByLabel(zh ? "应用密码" : "App password");
  const action = button(
    page,
    shared ? (zh ? "预览下载" : "Preview download") : zh ? "从远端拉取" : "Download",
  );
  async function pull(cancel = false) {
    await secret.fill("synthetic");
    page.once("dialog", (d) => {
      page.once("dialog", (next) => (cancel ? next.dismiss() : next.accept()));
      return d.accept();
    });
    await action.press("Enter");
  }
  return { secret, action, pull, reads: () => reads };
}

// Affect one history review only, after the named local transaction has started.
// Leave preview reads, IDB commit, and subsequent independent backups intact.
async function intercept(page: Page, write: number, fail = false) {
  await page.evaluate(
    ({ write, fail }) => {
      const get = IDBObjectStore.prototype.getAll;
      IDBObjectStore.prototype.getAll = function (...args) {
        const { capture } = window as unknown as { capture: { writes: string[] } };
        if (
          this.name !== "sessions" ||
          this.transaction.mode !== "readonly" ||
          capture.writes.length !== write
        )
          return get.apply(this, args);
        IDBObjectStore.prototype.getAll = get;
        if (fail) throw Error("synthetic post-commit failure");
        const req = get.apply(this, args);
        req.addEventListener(
          "success",
          (event) => {
            event.stopImmediatePropagation();
            window.addEventListener(
              `release-${write}`,
              () => req.dispatchEvent(new Event("success")),
              { once: true },
            );
            document.body.setAttribute(`data-held-${write}`, "yes");
          },
          { once: true },
        );
        return req;
      };
    },
    { write, fail },
  );
  return () => page.evaluate((write) => window.dispatchEvent(new Event(`release-${write}`)), write);
}

async function download(page: Page, name: string) {
  const file = page.waitForEvent("download");
  await button(page, name).press("Enter");
  return readFileSync(await (await file).path(), "utf8");
}

for (const zh of [false, true])
  for (const shared of [false, true]) {
    test(`${shared ? "Shared" : "Web"} download commits once even on refresh failure (${zh ? "zh" : "en"})`, async ({
      page,
    }) => {
      const { pull, secret, reads } = await setup(page, shared, zh);
      await pull(true);
      await expect(secret).toHaveValue("");
      await expect(status(page)).toBeEmpty();
      expect((await capture(page)).writes).toEqual([]);
      await intercept(page, 1, true);
      await pull();
      const notice = zh ? "无需再次下载" : "No need to download again";
      await expect(status(page)).toContainText(notice);
      await expect(status(page)).not.toContainText(/同步失败|Sync failed|同步成功|Sync complete/);
      await expect(secret).toHaveValue("");
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
        true,
      );
      await link(page, zh ? "训练记录" : "History").click();
      await expect(page.locator(".exports button:disabled")).toHaveCount(4);
      await expect(page.locator("main details,.trend,#direction-evidence")).toHaveCount(0);
      expect(JSON.parse(await download(page, zh ? "导出 JSON" : "Export JSON")).sessions).toEqual(
        shared ? [] : [first],
      );
      await link(page, zh ? "设置" : "Settings").click();
      await expect(status(page)).toContainText(notice);
      expect(await capture(page)).toMatchObject({ writes: ["pitchlab"], mic: 0, tones: [] });
      expect(reads()).toBe(shared ? 3 : 2);
      await page.reload();
      await expect(status(page)).toBeEmpty();
      await expect(page.getByLabel(zh ? "练习目标" : "Practice goal")).toHaveValue(
        shared ? "90" : "89",
      );
      if (shared)
        expect(
          await download(page, zh ? "下载跨平台原件" : "Download original shared archive"),
        ).toBe(archive);
      await link(page, zh ? "训练记录" : "History").click();
      if (!shared) await expect(page.locator("main summary")).toHaveCount(1);
      else
        await expect(
          page.getByText(zh ? "Apple · 仅成绩摘要" : "Apple · Summary only"),
        ).toBeVisible();
      expect((await capture(page)).writes).toEqual([]);
      expect(reads()).toBe(shared ? 3 : 2);
    });
  }

test("cancelling a later download retires success without another write", async ({ page }) => {
  const { pull, secret, reads } = await setup(page);
  await pull();
  await expect(status(page)).toHaveText("Sync complete");
  await expect(page.getByLabel("Practice goal")).toHaveValue("89");
  await pull(true);
  await expect(secret).toHaveValue("");
  await expect(status(page)).toBeEmpty();
  expect(JSON.parse(await download(page, "Export JSON")).sessions).toEqual([first]);
  expect((await capture(page)).writes).toEqual(["pitchlab"]);
  expect(reads()).toBe(2);
});

for (const external of [false, true]) {
  test(`a later clear in ${external ? "another" : "the same"} tab retires shared download success`, async ({
    page,
    context,
  }) => {
    const { pull, reads } = await setup(page, true);
    await pull();
    await expect(status(page)).toContainText("Saved in the shared section");
    const target = external ? await context.newPage() : page;
    if (external) {
      await muteAndObserve(target);
      await target.goto("/settings");
    }
    const original = button(target, "Download original shared archive");
    await expect(original).toBeVisible();
    target.once("dialog", (d) => d.accept());
    await button(target, "Clear history").press("Enter");
    await expect(original).toHaveCount(0);
    await expect(status(page)).toBeEmpty();
    await link(page, "History").click();
    await expect(page.locator(".exports small").first()).toContainText(
      external ? "Reload" : "Selection · 0",
    );
    await link(page, "Settings").click();
    await expect(status(page)).toBeEmpty();
    expect((await capture(page)).writes.length).toBe(external ? 1 : 2);
    if (external) expect((await capture(target)).writes).toEqual(["pitchlab"]);
    expect(reads()).toBe(2);
    await page.reload();
    await expect(status(page)).toBeEmpty();
    await expect(button(page, "Download original shared archive")).toHaveCount(0);
  });
}

test("aborted local transaction cannot claim that history was saved", async ({ page }) => {
  const { pull, secret } = await setup(page);
  await page.evaluate(() => {
    const add = IDBObjectStore.prototype.add;
    IDBObjectStore.prototype.add = function (...args) {
      const req = add.apply(this, args);
      if (this.name === "sessions") req.addEventListener("success", () => this.transaction.abort());
      return req;
    };
  });
  await pull();
  await expect(status(page)).toContainText("No local changes were saved.");
  await expect(secret).toHaveValue("");
  expect(JSON.parse(await download(page, "Export JSON")).sessions).toEqual([]);
  await expect(page.getByLabel("Practice goal")).toHaveValue("90");
  expect((await capture(page)).writes).toEqual(["pitchlab"]);
});

async function importSecond(page: Page) {
  page.once("dialog", (d) => d.accept());
  await page.getByLabel("Import JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [second] })),
  });
}

for (const fail of [false, true]) {
  test(`restore follows a superseding ${fail ? "failed" : "pending"} import review across remounts`, async ({
    page,
  }) => {
    const { pull, reads, action } = await setup(page);
    const older = await intercept(page, 1);
    await pull();
    await expect(page.locator("body")).toHaveAttribute("data-held-1", "yes");
    await expect(status(page)).toContainText("Saved on this device. Refreshing history");
    await expect(action).toBeDisabled();
    await action.evaluate((el) => el.dispatchEvent(new MouseEvent("click", { bubbles: true })));
    await link(page, "History").click();
    const latest = await intercept(page, 2, fail);
    await importSecond(page);
    if (fail)
      await expect(page.locator(".exports [role=status]")).toContainText("Import committed.");
    else await expect(page.locator("body")).toHaveAttribute("data-held-2", "yes");
    await link(page, "Settings").click();
    await expect(page.locator(".sync fieldset")).toHaveJSProperty("disabled", true);
    await expect(page.locator(".sync input[type=password]")).toBeDisabled();
    await expect(page.locator(".sync input[type=password]")).toHaveValue("");
    await older();
    await page.evaluate(
      () =>
        new Promise<void>((resolve) =>
          requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
        ),
    );
    if (!fail) {
      await expect(status(page)).toContainText("Refreshing history");
      await expect(page.locator(".sync fieldset")).toHaveJSProperty("disabled", true);
      await expect(page.locator(".sync input[type=password]")).toBeDisabled();
      await latest();
    }
    await expect(status(page)).toContainText(fail ? "No need to download again" : "Sync complete");
    await expect(page.locator(".sync fieldset")).toHaveJSProperty("disabled", false);
    await expect(page.locator(".sync input[type=password]")).toBeEnabled();
    expect(JSON.parse(await download(page, "Export JSON")).sessions).toEqual([second, first]);
    expect((await capture(page)).writes).toEqual(["pitchlab", "pitchlab"]);
    expect(reads()).toBe(1);
  });
}

test("another tab invalidates a pending restore without retrying it", async ({ page, context }) => {
  const { pull, reads } = await setup(page);
  const release = await intercept(page, 1);
  await pull();
  await expect(page.locator("body")).toHaveAttribute("data-held-1", "yes");
  const other = await context.newPage();
  await muteAndObserve(other);
  await other.goto("/history");
  await importSecond(other);
  await expect(other.locator(".exports [role=status]")).toHaveText("Import complete");
  await expect(status(page)).toContainText("No need to download again");
  await release();
  await expect(page.locator(".sync fieldset")).toHaveJSProperty("disabled", false);
  await expect(page.locator(".sync input[type=password]")).toBeEnabled();
  await expect(status(page)).toContainText("No need to download again");
  expect(JSON.parse(await download(page, "Export JSON")).sessions).toEqual([second, first]);
  expect((await capture(page)).writes).toEqual(["pitchlab"]);
  expect((await capture(other)).writes).toEqual(["pitchlab"]);
  expect(reads()).toBe(1);
});
