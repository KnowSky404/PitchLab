import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { expect, test, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
import { round } from "../tests/practice-fixture";
import { capture, muteAndObserve } from "./mutedListening";

const archive = readFileSync("shared/test-vectors/direction-exchange-v1.txt", "utf8").trimEnd();
const row = round(4, 20, 1200, 35, "assessment");
const incomplete = {
  ...row,
  appVersion: "0.3.0-dev.1",
  status: "incomplete",
  trials: row.trials.slice(0, 3),
  endedAt: null,
  summary: { ...row.summary, answered: 3, correct: 3, valid: 3, omissions: 17 },
};
async function snapshot(page: Page, language?: string) {
  return page.evaluate(
    async ({ language, incomplete, archive }) => {
      const db = await new Promise<IDBDatabase>((resolve, reject) => {
        const request = indexedDB.open("pitchlab", 3);
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => reject(request.error);
      });
      const tx = db.transaction(["sessions", "settings"], language ? "readwrite" : "readonly");
      const settings = tx.objectStore("settings");
      const sessions = tx.objectStore("sessions");
      if (language) {
        localStorage.setItem("pitchlab.language", language);
        sessions.put(incomplete);
        settings.put(
          { theme: "dark", target: 89, volume: 35, difficulty: 25, solfege: true },
          "user",
        );
        settings.put(archive, "pitchlab-direction-v1");
      }
      const rows = sessions.getAll(),
        values = settings.getAll();
      await new Promise<void>((resolve, reject) => {
        tx.oncomplete = () => resolve();
        tx.onabort = () => reject(tx.error);
      });
      db.close();
      return JSON.stringify([rows.result, values.result]);
    },
    { language, incomplete, archive },
  );
}

const routes = [
  ["distance", "RelativeDistance"],
  ["beat", "Beat"],
  ["intervals", "Intervals"],
  ["patterns", "Patterns"],
  ["notes", "GuidedNotes"],
  ["adaptive", "Adaptive"],
  ["compare", "ComparisonRoutes"],
  ["comparisons", "ComparisonRoutes"],
];
for (const [index, [path, chunk]] of routes.entries()) {
  test(`/${path} offers explicit reload and offline escape after a failed import`, async ({
    page,
    context,
  }) => {
    const en = index % 2 === 0;
    const records = path === "comparisons";
    await muteAndObserve(page);
    await page.goto(records ? "/history" : "/");
    if (!records) await openTrain(page);
    const main = page.getByRole("main");
    const entry = main.locator(`a[href="/${path}"]`);
    await expect(entry).toBeVisible();
    const before = await snapshot(page, en ? "en" : "zh-CN");
    await page.reload();
    await page.setViewportSize({ width: 320, height: 480 });
    let docs = 0,
      requests = 0,
      fail = true;
    page.on("request", (request) => {
      if (request.resourceType() === "document") docs++;
    });
    await page.route(`**/assets/${chunk}-*.js`, (route) => {
      requests++;
      return fail ? route.abort("failed") : route.continue();
    });
    const retry = main.getByRole("button", { name: en ? "Reload" : "重新加载" });
    const home = main.getByRole("link", { name: en ? "Back to Home" : "返回首页" });
    const alert = main.getByRole("alert");
    const quiet = async () => {
      expect(await capture(page)).toMatchObject({ mic: 0, tones: [], writes: [] });
      expect(await snapshot(page)).toBe(before);
    };
    await entry.click();
    await expect(alert).toContainText(
      records ? "记录页面加载失败" : en ? "Practice failed to load" : "练习加载失败",
    );
    await expect(main.locator("h1")).toBeFocused();
    await traverse(page);
    await expect(retry).toBeFocused();
    for (const width of [160, 320]) {
      await page.setViewportSize({ width, height: 480 });
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(
        width,
      );
      for (const action of [retry, home]) {
        expect((await action.boundingBox())?.height).toBeGreaterThanOrEqual(44);
      }
    }
    await context.setOffline(true);
    await expect(alert).toContainText(en ? "offline" : "离线");
    await expect(retry).toBeDisabled();
    await home.click();
    await expect(main.locator(".dashboard")).toBeVisible();
    await page.goBack();
    await expect(retry).toBeDisabled();
    await context.setOffline(false);
    await expect(retry).toBeEnabled();
    await quiet();
    expect([docs, requests]).toEqual([0, 1]);

    // A second failed import must still offer an escape, without a reload loop.
    await Promise.all([page.waitForEvent("domcontentloaded"), retry.click()]);
    await expect(alert).toBeVisible();
    await expect(home).toBeVisible();
    await quiet();
    expect([docs, requests]).toEqual([1, 2]);
    fail = false;
    await Promise.all([page.waitForEvent("domcontentloaded"), retry.press("Enter")]);
    if (records) {
      await expect(main.getByRole("checkbox")).not.toBeChecked();
      await expect(main.getByRole("checkbox")).toBeVisible();
    } else await expect(main.locator("button:enabled").first()).toBeVisible();
    if (path === "beat" || path === "patterns")
      await expect(main.getByRole("status")).toBeFocused();
    await expect(alert).toHaveCount(0);
    await expect(page).toHaveURL(`/${path}`);
    await quiet();
    expect([docs, requests]).toEqual([2, 3]);
    await page.goBack();
    await expect(entry).toBeVisible();
  });
}

for (const [path, chunk, language] of [
  ["beat", "Beat", "en"],
  ["patterns", "Patterns", "zh-CN"],
  ["notes", "GuidedNotes", "zh-CN"],
  ["distance", "RelativeDistance", "en"],
  ["intervals", "Intervals", "zh-CN"],
  ["adaptive", "Adaptive", "en"],
]) {
  for (const entry of ["catalog", "direct", "back"]) {
    test(`delayed /${path} preserves header focus via ${entry}`, async ({ page }) => {
      await muteAndObserve(page);
      await page.addInitScript((lang) => localStorage.setItem("pitchlab.language", lang), language);
      await page.setViewportSize({ width: 320, height: 460 });
      const url = `**/assets/${chunk}-*.js`;
      let release!: () => void;
      const pending = new Promise<void>((resolve) => {
        release = resolve;
      });
      await page.route(url, async (route) => {
        await pending;
        await route.continue();
      });
      const main = page.locator("main");
      const link = main.locator(`a[href="/${path}"]`);
      if (entry === "direct") await page.goto(`/${path}`, { waitUntil: "domcontentloaded" });
      else {
        await page.goto("/");
        await openTrain(page);
        await link.press("Enter");
      }
      await expect(main.locator("p[role=status]")).toBeVisible();
      if (entry === "back") {
        await page.goBack();
        await expect(link).toBeVisible();
      }
      const en = language === "en";
      const volume = page.getByRole("button", { name: en ? "Volume" : "音量", exact: true });
      await volume.press("Enter");
      // Volume opens directly before the slider.
      await traverse(page);
      const slider = page.getByRole("slider");
      await expect(slider).toBeFocused();
      const done = page.getByRole("button", { name: en ? "Done" : "完成", exact: true });
      if (entry === "direct") await traverse(page);
      const active = entry === "direct" ? done : slider;
      await expect(active).toBeFocused();
      const loaded = page.waitForResponse(url);
      release();
      await (await loaded).finished();
      if (entry === "back") {
        await expect(page).toHaveURL("/train");
        await expect(link).toBeVisible();
      } else if (path === "beat" || path === "patterns")
        await expect(main.getByRole("button", { name: /Start and play|开始并播放/ })).toBeEnabled();
      else await expect(main.locator("button:enabled").first()).toBeVisible();
      await expect(active).toBeFocused();
      if (entry !== "direct") await traverse(page);
      await expect(done).toBeFocused();
      expect(await capture(page)).toMatchObject({ mic: 0, tones: [], writes: [] });
    });
  }
}

for (const records of [false, true]) {
  test(`slow comparison import via ${records ? "records" : "practice"} cannot open storage or start training`, async ({
    page,
    context,
  }) => {
    await muteAndObserve(page);
    await page.addInitScript(
      (language) => {
        localStorage.setItem("pitchlab.language", language);
        const open = IDBFactory.prototype.open;
        IDBFactory.prototype.open = function (...args) {
          if (args[0] === "pitchlab-exercises")
            document.documentElement.dataset.exercises = "opened";
          return open.apply(this, args);
        };
      },
      records ? "en" : "zh-CN",
    );
    await page.setViewportSize({ width: 320, height: 460 });
    let release!: () => void;
    const wait = new Promise<void>((resolve) => {
      release = resolve;
    });
    let requests = 0;
    await page.route("**/assets/ComparisonRoutes-*.js", async (route) => {
      requests++;
      await wait;
      await route.continue();
    });
    await page.goto("/");
    const main = page.locator("main");
    await expect(main.locator(".dashboard")).toBeVisible();
    if (records) await page.locator('header a[href="/history"]').click();
    else await openTrain(page);
    const practice = main.locator('a[href="/compare"]');
    const results = main.locator('a[href="/comparisons"]');
    const entry = records ? results : practice;
    await expect(entry).toBeVisible();
    expect(requests).toBe(0);
    await entry.press("Enter");
    await expect(main.getByRole("status")).toHaveText(
      records ? "Pitch and amplitude records…" : "音高与振幅…",
    );
    await expect.poll(() => requests).toBe(1);
    await expect(main.locator("button,input,select")).toHaveCount(0);
    await page.goBack();
    await expect(entry).toBeVisible();
    const loaded = page.waitForResponse("**/assets/ComparisonRoutes-*.js");
    release();
    await (await loaded).finished();
    await expect(entry).toBeVisible();
    await expect(page).toHaveURL(records ? "/history" : "/train");
    await context.setOffline(true);
    await entry.press("Enter");
    const consent = main.getByRole("checkbox");
    const choice = main.locator("select").first();
    await expect(records ? consent : choice).toBeVisible();
    await (records ? practice : results).press("Enter");
    await expect(records ? choice : consent).toBeVisible();
    if (records) await results.press("Enter");
    await expect(consent).not.toBeChecked();
    await expect(main.getByRole("button").first()).toBeDisabled();
    await expect(page.locator("html")).not.toHaveAttribute("data-exercises", "opened");
    await expect(main.getByRole("alert")).toHaveCount(0);
    expect(requests).toBe(1);
    expect(await capture(page)).toMatchObject({ mic: 0, tones: [], writes: [] });
  });
}

test("a late practice mount respects keyboard focus in the volume control", async ({ page }) => {
  await muteAndObserve(page);
  await page.setViewportSize({ width: 320, height: 480 });
  let release!: () => void;
  const wait = new Promise<void>((resolve) => {
    release = resolve;
  });
  await page.route("**/assets/ComparisonRoutes-*.js", async (route) => {
    await wait;
    await route.continue();
  });
  await page.goto("/");
  await openTrain(page);
  await page.locator('main a[href="/compare"]').press("Enter");
  await expect(page.locator("main p[role=status]")).toBeVisible();
  await page.getByRole("button", { name: "Volume", exact: true }).press("Enter");
  const slider = page.getByRole("slider");
  await slider.focus();
  await expect(slider).toBeFocused();
  release();
  await expect(page.getByRole("combobox", { name: "Exercise" })).toBeVisible();
  await expect(slider).toBeFocused();
  expect(await capture(page)).toMatchObject({ mic: 0, tones: [], writes: [] });
});
