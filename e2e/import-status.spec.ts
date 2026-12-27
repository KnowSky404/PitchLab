import { expect, test, type Dialog, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { round } from "../tests/practice-fixture";
import { capture, muteAndObserve } from "./mutedListening";

const input = (page: Page) => page.locator(".exports input[type=file]");
const status = (page: Page) => page.locator(".exports [role=status]");
const json = (id: number) =>
  JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [round(id, 9)] });
async function choose(page: Page, text: string, accept = true) {
  page.once("dialog", (d) => (accept ? d.accept() : d.dismiss()));
  await input(page).setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(text),
  });
}
async function verify(page: Page, writes: number) {
  expect(await capture(page)).toMatchObject({
    writes: Array(writes).fill("pitchlab"),
    mic: 0,
    tones: [],
  });
  expect(await page.evaluate(() => "audioNow" in window)).toBe(false);
}
// Hold exactly one read. Its eventual success or rejection must be inert after cancellation.
async function delayFile(page: Page, reject = false) {
  await page.evaluate((reject) => {
    const text = File.prototype.text;
    File.prototype.text = async function () {
      File.prototype.text = text;
      const contents = await text.call(this);
      await new Promise<void>((resolve) => {
        window.addEventListener("release-file", () => resolve(), { once: true });
        document.body.dataset.waiting = "yes";
      });
      delete document.body.dataset.waiting;
      if (reject) throw Error("synthetic");
      return contents;
    };
  }, reject);
  return async () => {
    await expect(page.locator("body")).toHaveAttribute("data-waiting", "yes");
    await page.evaluate(() => window.dispatchEvent(new Event("release-file")));
    await expect(page.locator("body")).not.toHaveAttribute("data-waiting", "yes");
  };
}

async function duplicate(page: Page) {
  await expect(input(page)).toBeDisabled();
  const dialogs: string[] = [];
  const listener = (dialog: Dialog) => {
    dialogs.push(dialog.message());
    void dialog.dismiss();
  };
  page.on("dialog", listener);
  await input(page).evaluate((el, text) => {
    const input = el as HTMLInputElement;
    const files = new DataTransfer();
    files.items.add(new File([text], "duplicate.json"));
    for (let i = 0; i < 2; i++) {
      input.click();
      input.files = files.files;
      input.dispatchEvent(new Event("change", { bubbles: true }));
    }
  }, json(99));
  page.off("dialog", listener);
  expect(dialogs).toEqual([]);
}

test.beforeEach(async ({ page }) => muteAndObserve(page));
for (const en of [true, false]) {
  test(`ordinary import cancels before storage and rejects late reads (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    if (!en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
    await page.setViewportSize({ width: 320, height: 480 });
    await page.goto("/history");
    const complete = en ? "Import complete" : "导入完成";
    const cancelled = en ? "Import cancelled" : "已取消导入";
    const cancel = page.getByRole("button", {
      name: en ? "Cancel import" : "取消导入",
      exact: true,
    });
    await choose(page, json(1));
    await expect(status(page)).toHaveText(complete);
    // Firefox can deliver cancel as soon as Playwright intercepts the picker.
    // Verify the earlier activation separately before exercising that picker.
    await input(page).evaluate((el) =>
      el.addEventListener("click", (event) => event.preventDefault(), { once: true }),
    );
    await input(page).press("Enter");
    await expect(status(page)).toBeEmpty();
    const [picker] = await Promise.all([
      page.waitForEvent("filechooser"),
      input(page).press("Enter"),
    ]);
    await expect(status(page)).not.toHaveText(complete);
    await picker.setFiles([]);
    await input(page).dispatchEvent("cancel");
    await expect(status(page)).toContainText(cancelled);
    await choose(page, json(1));
    await expect(status(page)).toHaveText(complete);
    await choose(page, json(2), false);
    await expect(status(page)).toContainText(cancelled);
    await verify(page, 2);

    const release = await delayFile(page);
    await input(page).focus();
    await choose(page, json(2));
    await expect(status(page)).toHaveText(en ? "Reading file…" : "正在读取文件…");
    await expect(cancel).toBeFocused();
    expect((await cancel.boundingBox())?.height).toBeGreaterThanOrEqual(44);
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(
      320,
    );
    await duplicate(page);
    await cancel.press("Enter");
    await expect(input(page)).toBeFocused();
    await expect(status(page)).toContainText(cancelled);
    await verify(page, 2);
    await choose(page, json(3));
    await expect(status(page)).toHaveText(complete);
    await release();
    await expect(status(page)).toHaveText(complete);
    await verify(page, 3);
    await page.reload();
    await expect(page.locator("main details")).toHaveCount(2);
    const [file] = await Promise.all([
      page.waitForEvent("download"),
      page.getByRole("button", { name: en ? "Selected JSON" : "所选 JSON" }).click(),
    ]);
    expect(JSON.parse(await readFile(await file.path(), "utf8")).sessions).toEqual([
      round(3, 9),
      round(1, 9),
    ]);
  });
}

test("leaving History retires the read and a late error cannot unlock a pending commit", async ({
  page,
}) => {
  await page.goto("/history");
  const reject = await delayFile(page, true);
  await choose(page, json(1));
  await expect(status(page)).toHaveText("Reading file…");
  await page.locator("a.brand").click();
  await page.goBack();
  await expect(input(page)).toBeEnabled();
  await verify(page, 0);
  await page.evaluate(() => {
    const add = IDBObjectStore.prototype.add;
    IDBObjectStore.prototype.add = function (value, ...keys) {
      const request = add.call(this, value, ...keys);
      IDBObjectStore.prototype.add = add;
      request.addEventListener(
        "success",
        (event) => {
          event.stopImmediatePropagation();
          window.addEventListener(
            "release-add",
            () => request.dispatchEvent(new Event("success")),
            { once: true },
          );
          document.body.dataset.held = "yes";
        },
        { once: true },
      );
      return request;
    };
  });
  await choose(page, json(2));
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await reject();
  await expect(status(page)).toHaveText("Importing sessions…");
  await expect(page.getByRole("button", { name: "Cancel import" })).toHaveCount(0);
  await duplicate(page);
  await page.locator("a.brand").click();
  await page.goBack();
  await duplicate(page);
  await expect(status(page)).toHaveText("Importing sessions…");
  await page.evaluate(() => window.dispatchEvent(new Event("release-add")));
  await expect(status(page)).toHaveText("Import complete");
  await expect(input(page)).toBeEnabled();
  await expect(page.locator("main details")).toHaveCount(1);
  await verify(page, 1);
  await page.locator("a.brand").click();
  await page.goBack();
  await expect(status(page)).toBeEmpty();
  await verify(page, 1);
});

test("page exit, unreadable files and unknown versions cannot start a write", async ({ page }) => {
  await page.goto("/history");
  const release = await delayFile(page);
  await choose(page, json(1));
  await expect(status(page)).toHaveText("Reading file…");
  await page.evaluate(() => window.dispatchEvent(new Event("pagehide")));
  await release();
  await expect(status(page)).toContainText("Import cancelled");
  const reject = await delayFile(page, true);
  await choose(page, json(1));
  await reject();
  await expect(status(page)).toContainText("Import failed");
  for (const invalid of [
    '{"sessions":',
    JSON.stringify({ ...JSON.parse(json(2)), schemaVersion: 3 }),
  ]) {
    await choose(page, invalid);
    await expect(status(page)).toContainText("Import failed");
    await expect(input(page)).toBeEnabled();
  }
  await verify(page, 0);
  await expect(page.locator("main details")).toHaveCount(0);
});
