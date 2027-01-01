import { expect, test, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { round } from "../tests/practice-fixture";
import { capture, muteAndObserve } from "./mutedListening";

const remaining = round(1, 9, 700, 35, "assessment");
const removed = round(2, 10, 700, 35, "assessment");
const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const derived = (page: Page) => page.locator("main details, #direction-evidence, .trend, .stats");
const selection = (page: Page) => page.locator(".exports > small[aria-live]");

async function seed(page: Page, en = true) {
  await muteAndObserve(page);
  if (!en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.setViewportSize({ width: 320, height: 460 });
  await page.goto("/history");
  page.once("dialog", (d) => d.accept());
  await page.locator(".exports input").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(
      JSON.stringify({ exportVersion: 1, schemaVersion: 1, sessions: [remaining, removed] }),
    ),
  });
  await expect(page.locator(".exports [role=status]")).toHaveText(
    en ? "Import complete" : "导入完成",
  );
  await page.reload();
  await expect(page.locator("#direction-evidence")).toBeVisible();
  await expect(page.locator(".trend").first()).toBeVisible();
  await page.locator("summary").first().click();
}

async function contents(page: Page, name: string) {
  const file = page.waitForEvent("download");
  await button(page, name).press("Enter");
  return readFile(await (await file).path(), "utf8");
}

async function remove(page: Page, en = true) {
  page.once("dialog", (d) => d.accept());
  await button(page, en ? "Delete session" : "删除记录").press("Enter");
}

for (const en of [false, true]) {
  test(`stale history cannot expose details or derived downloads (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    await seed(page, en);
    const downloads: string[] = [];
    page.on("download", (file) => downloads.push(file.suggestedFilename()));
    const full = en ? "Export JSON" : "导出 JSON";
    const single = en ? "Session JSON" : "本次 JSON";
    const formats = en
      ? ["Selected JSON", "Sessions CSV", "Trials CSV", "Analysis report (.md)"]
      : ["所选 JSON", "会话 CSV", "逐题 CSV", "分析报告 (.md)"];
    page.once("dialog", (d) => d.dismiss());
    await button(page, en ? "Delete session" : "删除记录").press("Enter");
    await expect(button(page, single)).toBeVisible();
    expect((await capture(page)).writes).toEqual([]);
    await page.evaluate(() => {
      const get = IDBObjectStore.prototype.getAll;
      IDBObjectStore.prototype.getAll = function (...args) {
        if (this.name === "sessions" && this.transaction.mode === "readonly") {
          IDBObjectStore.prototype.getAll = get;
          throw Error("synthetic refresh failure");
        }
        return get.apply(this, args);
      };
    });
    await remove(page, en);
    await expect(selection(page)).toContainText(en ? "Reload the page" : "请重新加载页面");
    await expect(derived(page)).toHaveCount(0);
    await expect(page.getByText(single, { exact: true })).toHaveCount(0);
    await expect(page.locator(".exports input")).toBeEnabled();
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
      true,
    );
    for (const name of formats) {
      const action = button(page, name);
      await expect(action).toBeDisabled();
      await action.evaluate((el) => el.dispatchEvent(new MouseEvent("click", { bubbles: true })));
    }
    expect(JSON.parse(await contents(page, full)).sessions).toEqual([remaining]);
    expect(downloads).toEqual(["pitchlab-v1.json"]);
    expect(await capture(page)).toMatchObject({ writes: ["pitchlab"], mic: 0, tones: [] });
    await page.reload();
    await expect(page.locator("summary")).toHaveCount(1);
    await page.locator("summary").click();
    for (const name of [single, formats[0]])
      expect(JSON.parse(await contents(page, name)).sessions).toEqual([remaining]);
    for (const name of formats.slice(1, 3)) {
      const csv = await contents(page, name);
      expect(csv).toContain(remaining.sessionId);
      expect(csv).not.toContain(removed.sessionId);
    }
    expect(await contents(page, formats[3])).toContain("1 / 20 / 0");
    expect((await capture(page)).writes).toEqual([]);
  });
}

test("other windows retire an open history and its expanded row after a commit", async ({
  page,
  context,
}) => {
  await seed(page);
  const other = await context.newPage();
  await other.addInitScript(() => localStorage.setItem("pitchlab.language", "en"));
  await other.goto("/history");
  await other.locator("summary").first().click();
  await remove(other);
  await expect(other.locator("summary")).toHaveCount(1);
  await expect(selection(page)).toContainText("Reload the page");
  await expect(derived(page)).toHaveCount(0);
  await expect(button(page, "Selected JSON")).toBeDisabled();
  expect(JSON.parse(await contents(page, "Export JSON")).sessions).toEqual([remaining]);
  await page.locator("a.brand").click();
  await expect(page.locator(".dashboard")).toContainText("Training history is hidden");
  await expect(derived(page)).toHaveCount(0);
  expect((await capture(page)).writes).toEqual([]);
});

for (const destination of ["focus", "overview", "history"]) {
  test(`without notifications, recheck on ${destination} after another tab deletes`, async ({
    page,
    context,
  }) => {
    await context.addInitScript(() =>
      Object.defineProperty(window, "BroadcastChannel", { value: undefined }),
    );
    await seed(page);
    if (destination === "history") await page.locator("a.brand").click();
    const other = await context.newPage();
    await other.goto("/history");
    await other.locator("summary").first().click();
    await remove(other);
    await expect(other.locator("summary")).toHaveCount(1);
    if (destination === "focus")
      await page.evaluate(() => window.dispatchEvent(new Event("focus")));
    else if (destination === "history")
      await page.getByRole("link", { name: "Records", exact: true }).click();
    else await page.locator("a.brand").click();
    await expect(page.locator("main summary")).toHaveCount(1);
    await expect(page.locator(".trend")).toHaveCount(0);
    await expect(page.locator("main summary")).toContainText("45%");
    expect((await capture(page)).writes).toEqual([]);
  });
}

test("restoring a cached page requires review before showing any previous sessions", async ({
  page,
}) => {
  await seed(page);
  await page.evaluate(() =>
    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true })),
  );
  await expect(selection(page)).toContainText("Reload the page");
  await expect(derived(page)).toHaveCount(0);
  expect(JSON.parse(await contents(page, "Export JSON")).sessions).toEqual([removed, remaining]);
  expect((await capture(page)).writes).toEqual([]);
  await page.reload();
  await expect(page.locator("summary")).toHaveCount(2);
});

for (const name of [
  "Session JSON",
  "Selected JSON",
  "Sessions CSV",
  "Trials CSV",
  "Analysis report (.md)",
]) {
  test(`${name} rejects a silent same-ID edit before generating a file`, async ({ page }) => {
    await page.addInitScript(() =>
      Object.defineProperty(window, "BroadcastChannel", { value: undefined }),
    );
    await seed(page);
    const changed = { ...removed, durationMs: removed.durationMs + 1 };
    await page.evaluate(async (row) => {
      const db = await new Promise<IDBDatabase>((resolve, reject) => {
        const open = indexedDB.open("pitchlab");
        open.onsuccess = () => resolve(open.result);
        open.onerror = () => reject(open.error);
      });
      const tx = db.transaction("sessions", "readwrite");
      tx.objectStore("sessions").put(row);
      await new Promise<void>((resolve, reject) => {
        tx.oncomplete = () => resolve();
        tx.onabort = () => reject(tx.error);
      });
      db.close();
    }, changed);
    const downloads: string[] = [];
    page.on("download", (file) => downloads.push(file.suggestedFilename()));
    await button(page, name).evaluate((el) => {
      if (!(el instanceof HTMLButtonElement)) throw Error("expected button");
      el.click();
      el.click();
    });
    await expect(selection(page)).toContainText("Reload the page");
    await expect(derived(page)).toHaveCount(0);
    expect(JSON.parse(await contents(page, "Export JSON")).sessions).toEqual([changed, remaining]);
    expect(downloads).toEqual(["pitchlab-v1.json"]);
    expect((await capture(page)).writes).toEqual(["pitchlab"]);
  });
}

const reviewedFormats = [
  "Session JSON",
  "Selected JSON",
  "Sessions CSV",
  "Trials CSV",
  "Analysis report (.md)",
] as const;

type DuringVerification =
  "open" | "close" | "reopen" | "filter" | "restore-filter" | "leave" | "pagehide" | "invalidate";

// Keep the real verification transaction alive across a render. Do not replace
// its result, release a retired request, or change the application's clocks.
async function pendingExport(page: Page, action: DuringVerification, name: string) {
  await page.evaluate(
    ({ action, name }) => {
      const details = document.querySelector<HTMLDetailsElement>("main details");
      if (!details?.open) throw Error("Missing open record");
      const target = Array.from(document.querySelectorAll("main button")).find(
        (el) => el.textContent?.trim() === name,
      );
      if (!(target instanceof HTMLButtonElement)) throw Error("Missing export action");
      const root = document.documentElement;
      root.dataset.exports = "0";
      const download = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function () {
        if (this.download) root.dataset.exports = String(Number(root.dataset.exports) + 1);
        download.call(this);
      };
      const read = IDBObjectStore.prototype.getAll;
      IDBObjectStore.prototype.getAll = function (...args) {
        const request = read.apply(this, args);
        if (this.name !== "sessions" || this.transaction.mode !== "readonly") return request;
        IDBObjectStore.prototype.getAll = read;
        this.transaction.addEventListener("complete", () => {
          requestAnimationFrame(() => {
            root.dataset.checked = "yes";
          });
        });
        request.addEventListener("success", () => {
          let hold = true;
          const keepAlive = () => {
            if (hold) this.count().onsuccess = keepAlive;
          };
          keepAlive();
          requestAnimationFrame(() =>
            requestAnimationFrame(() => {
              hold = false;
            }),
          );
          // A second activation must not supersede the first or start another download.
          target.click();
          if (action === "open") details.dispatchEvent(new Event("toggle"));
          if (action === "close" || action === "reopen") {
            details.open = false;
            if (action === "reopen") details.open = true;
          }
          if (action === "filter" || action === "restore-filter") {
            const mode = document.querySelectorAll("main .filters select")[1] as HTMLSelectElement;
            // Both rows are assessments. The selected meaning changes without changing their IDs.
            for (const value of action === "filter" ? ["assessment"] : ["assessment", ""]) {
              mode.value = value;
              mode.dispatchEvent(new Event("change", { bubbles: true }));
            }
          }
          if (action === "leave") {
            const link = document.querySelector<HTMLAnchorElement>("a.brand");
            if (!link) throw Error("Missing home link");
            link.click();
          }
          if (action === "pagehide") window.dispatchEvent(new PageTransitionEvent("pagehide"));
          if (action === "invalidate")
            window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
        });
        return request;
      };
    },
    { action, name },
  );
}

for (const name of reviewedFormats) {
  test(`reviewed download survives the delayed opening toggle exactly once: ${name}`, async ({
    page,
  }) => {
    await seed(page);
    await page.reload();
    const summary = page.locator("summary").first();
    // Delay only React's observation of the opening event. The native row
    // really opens, and the keyboard gesture and export use the production path.
    await summary.evaluate((el) => {
      const details = el.closest("details");
      if (!details) throw Error("Missing disclosure");
      details.addEventListener(
        "toggle",
        (e) => {
          e.stopImmediatePropagation();
          details.dataset.deferred = "yes";
        },
        { capture: true, once: true },
      );
    });
    await summary.click();
    await expect(page.locator("details[open]").first()).toHaveAttribute("data-deferred", "yes");
    await pendingExport(page, "open", name);
    const files: string[] = [];
    page.on("download", (f) => files.push(f.suggestedFilename()));
    const file = await contents(page, name);
    await expect(page.locator("html")).toHaveAttribute("data-checked", "yes");
    await expect(page.locator("html")).toHaveAttribute("data-exports", "1");
    const expected = {
      "Session JSON": "session.json",
      "Selected JSON": "selection.json",
      "Sessions CSV": "sessions.csv",
      "Trials CSV": "trials.csv",
      "Analysis report (.md)": "report.md",
    };
    expect(files).toEqual([`pitchlab-${expected[name]}`]);
    if (name.endsWith("JSON"))
      expect(JSON.parse(file).sessions).toEqual(
        name === "Session JSON" ? [removed] : [removed, remaining],
      );
    else if (name.endsWith("CSV")) {
      const [header, ...lines] = file.split("\r\n");
      const trials = name === "Trials CSV";
      expect(header.split(",")).toContain(trials ? "trialId" : "durationMs");
      expect(lines).toHaveLength(trials ? 40 : 2);
      for (const row of [removed, remaining]) {
        expect(lines.filter((line) => line.startsWith(`"${row.sessionId}",`))).toHaveLength(
          trials ? 20 : 1,
        );
      }
    } else expect(file).toContain("2 / 40 / 0");
    expect((await capture(page)).writes).toEqual([]);
  });
}

for (const action of [
  "close",
  "reopen",
  "filter",
  "restore-filter",
  "leave",
  "pagehide",
  "invalidate",
] as const) {
  test(`pending reviewed download is retired on ${action}`, async ({ page }) => {
    await seed(page);
    const files: string[] = [];
    page.on("download", (f) => files.push(f.suggestedFilename()));
    const name = action === "filter" ? "Selected JSON" : "Session JSON";
    await pendingExport(page, action, name);
    await button(page, name).press("Enter");
    await expect(page.locator("html")).toHaveAttribute("data-checked", "yes");
    if (action === "leave") await expect(page.locator(".dashboard")).toBeVisible();
    if (action === "invalidate") await expect(derived(page)).toHaveCount(0);
    if (action === "close") await expect(page.locator("details[open]")).toHaveCount(0);
    if (action === "reopen") await expect(page.locator("details[open]")).toHaveCount(1);
    if (action === "restore-filter")
      await expect(page.locator(".filters select").nth(1)).toHaveValue("");
    if (action === "filter")
      await expect(page.locator(".filters select").nth(1)).toHaveValue("assessment");
    await expect(page.locator("html")).toHaveAttribute("data-exports", "0");
    expect(files).toEqual([]);
    expect((await capture(page)).writes).toEqual([]);
  });
}
