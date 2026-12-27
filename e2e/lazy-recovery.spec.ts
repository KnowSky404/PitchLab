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
];
for (const [index, [path, chunk]] of routes.entries()) {
  test(`/${path} offers explicit reload and offline escape after a failed import`, async ({
    page,
    context,
  }) => {
    const en = index % 2 === 0;
    await muteAndObserve(page);
    await page.goto("/");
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
    const home = main.getByRole("link", { name: en ? "Back to overview" : "返回概览" });
    const alert = main.getByRole("alert");
    const quiet = async () => {
      expect(await capture(page)).toMatchObject({ mic: 0, tones: [], writes: [] });
      expect(await snapshot(page)).toBe(before);
    };
    await entry.click();
    await expect(alert).toContainText(en ? "Practice failed to load" : "练习加载失败");
    await expect(main.locator("h1")).toBeFocused();
    await page.keyboard.press("Tab");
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
    await expect(entry).toBeVisible();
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
    await expect(main.locator("button:enabled").first()).toBeVisible();
    await expect(alert).toHaveCount(0);
    await expect(page).toHaveURL(`/${path}`);
    await quiet();
    expect([docs, requests]).toEqual([2, 3]);
    await page.goBack();
    await expect(entry).toBeVisible();
  });
}
