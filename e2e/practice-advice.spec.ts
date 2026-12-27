import { expect, test, type Page } from "@playwright/test";
import { readFileSync } from "node:fs";
import { round } from "../tests/practice-fixture";
import { capture, muteAndObserve } from "./mutedListening";

const advice = (page: Page) => page.getByRole("region", { name: /今日建议|Today’s tip/ });
const link = (page: Page, name: string) => page.getByRole("link", { name, exact: true });
const archive = readFileSync("shared/test-vectors/direction-exchange-v1.txt", "utf8").trimEnd();

async function seed(page: Page, rows: ReturnType<typeof round>[], language = "en") {
  await muteAndObserve(page);
  await page.goto("/");
  await expect(advice(page)).toBeVisible();
  await page.evaluate(
    async ({ rows, language, settings, archive }) => {
      localStorage.setItem("pitchlab.language", language);
      const db = await new Promise<IDBDatabase>((resolve, reject) => {
        const request = indexedDB.open("pitchlab", 3);
        request.onsuccess = () => resolve(request.result);
        request.onerror = () => reject(request.error);
      });
      const tx = db.transaction(["sessions", "settings"], "readwrite");
      for (const row of rows) tx.objectStore("sessions").put(row);
      tx.objectStore("settings").put(settings, "user");
      tx.objectStore("settings").put(archive, "pitchlab-direction-v1");
      await new Promise<void>((resolve, reject) => {
        tx.oncomplete = () => resolve();
        tx.onabort = () => reject(tx.error);
      });
      db.close();
    },
    {
      rows,
      language,
      settings: { theme: "system", volume: 35, solfege: true, target: 89, difficulty: 25 },
      archive,
    },
  );
  await page.reload();
  await expect(advice(page)).toBeVisible();
}

async function silent(page: Page) {
  expect(await capture(page)).toMatchObject({ tones: [], writes: [], mic: 0 });
  expect(await page.evaluate(() => "audioNow" in window)).toBe(false);
}

test("advice uses exactly the matching scores and re-evaluates them against the current goal", async ({
  page,
}) => {
  await seed(page, [
    round(5, 20, 200, 35, "assessment"),
    round(4, 9),
    round(3, 1, 200, 40),
    round(2, 10),
    round(1, 3),
  ]);
  const panel = advice(page);
  await expect(panel).toContainText("Current goal 89%");
  await expect(panel).toContainText("At least 9 correct out of 10");
  await expect(panel).toContainText("200 cents · App volume 35% · 110–880 Hz");
  await expect(panel.locator("dd")).toHaveText(["9/10 Goal met", "10/10 Goal met"]);
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=100");
  await panel.getByRole("link").press("Enter");
  await expect(page.getByRole("button", { name: "100 cents", exact: true })).toHaveAttribute(
    "aria-pressed",
    "true",
  );
  await expect(page.getByRole("button", { name: "Start Practice" })).toBeVisible();
  await silent(page);
  await link(page, "Settings").click();
  await expect(page.getByLabel("Default interval")).toHaveValue("25");
  await expect(page.getByLabel("Practice goal")).toHaveValue("89");
  await page.getByLabel("Practice goal").selectOption("100");
  await link(page, "Overview").click();
  await expect(panel.locator("dd")).toHaveText(["9/10 Below goal", "10/10 Goal met"]);
  await expect(panel).toContainText("At least 10 correct out of 10");
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=200");
  await link(page, "Start training").click();
  await expect(page.getByRole("button", { name: "25 cents", exact: true })).toHaveAttribute(
    "aria-pressed",
    "true",
  );
  expect((await capture(page)).writes).toHaveLength(1);
});

test("assessment and exchange rows alone cannot produce practice advice scores", async ({
  page,
}) => {
  await seed(page, [round(1, 20, 700, 35, "assessment")]);
  await expect(advice(page).locator("dd")).toHaveCount(0);
  await expect(advice(page)).not.toContainText(/700|20\/20|8\/10|Goal met/);
  await expect(advice(page).getByRole("link")).toHaveAttribute("href", "/direction?level=1200");
  await silent(page);
});

test("deleting and reimporting a Web round updates the pair without using the shared archive", async ({
  page,
}) => {
  const removed = round(2, 10, 700);
  await seed(page, [removed, round(1, 9, 700)], "zh-CN");
  const panel = advice(page);
  await expect(panel.locator("dd")).toHaveText(["10/10 达标", "9/10 达标"]);
  await link(page, "训练记录").click();
  await page.locator("summary").first().click();
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "删除记录", exact: true }).click();
  await expect(page.locator("summary")).toHaveCount(1);
  await link(page, "训练概览").click();
  await expect(panel).toContainText("目前只有一组");
  await expect(panel.locator("dd")).toHaveText(["9/10 达标"]);
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=700");
  await link(page, "训练记录").click();
  page.once("dialog", (d) => d.accept());
  await page.getByLabel("导入 JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(
      JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [removed] }),
    ),
  });
  await expect(page.getByText("导入完成")).toBeVisible();
  await link(page, "训练概览").click();
  await expect(panel.locator("dd")).toHaveText(["10/10 达标", "9/10 达标"]);
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=400");
});

async function failRefresh(page: Page) {
  await page.evaluate(() => {
    const getAll = IDBObjectStore.prototype.getAll;
    IDBObjectStore.prototype.getAll = function (...args) {
      if (this.name === "sessions" && this.transaction.mode === "readonly")
        throw Error("synthetic");
      return getAll.apply(this, args);
    };
  });
}

test("a failed history refresh after import suppresses stale advice until reload", async ({
  page,
}) => {
  await seed(page, [round(1, 10)]);
  await link(page, "History").click();
  await failRefresh(page);
  page.once("dialog", (d) => d.accept());
  await page.getByLabel("Import JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(
      JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [round(2, 9)] }),
    ),
  });
  await expect(page.getByText(/Import failed/)).toBeVisible();
  await link(page, "Overview").click();
  await expect(advice(page)).toContainText("Reload the page");
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  await page.reload();
  await expect(advice(page).locator("dd")).toHaveText(["9/10 Goal met", "10/10 Goal met"]);
  await silent(page);
});

test("a failed history refresh after deletion suppresses stale advice until reload", async ({
  page,
}) => {
  await seed(page, [round(2, 9), round(1, 10)]);
  await page.locator("summary").first().click();
  await failRefresh(page);
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Delete session", exact: true }).click();
  await expect(page.getByRole("alert")).toContainText("Deletion committed");
  await expect(advice(page)).toContainText("Reload the page");
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  await page.reload();
  await expect(advice(page).locator("dd")).toHaveText(["10/10 Goal met"]);
  await silent(page);
});

for (const english of [false, true]) {
  test(`smallest preset and short keyboard layout (${english ? "en" : "zh"})`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: english ? "dark" : "light" });
    const rows = [round(2, 10, 10), round(1, 9, 10)].map((row) => ({
      ...row,
      protocol: { ...row.protocol, minHz: 109.12345678901234, maxHz: 880.1234567890123 },
    }));
    await seed(page, rows, english ? "en" : "zh-CN");
    const panel = advice(page),
      action = panel.getByRole("link");
    await expect(panel).toContainText(english ? "smallest preset" : "最小预设");
    await expect(action).toHaveAttribute("href", "/direction?level=10");
    for (const width of [320, 160]) {
      await page.setViewportSize({ width, height: 360 });
      await page.locator(".lower summary").last().focus();
      await page.keyboard.press("Tab");
      await expect(action).toBeFocused();
      expect(
        await action.evaluate((el) => {
          const r = el.getBoundingClientRect(),
            nav = document.querySelector("nav");
          const bottom =
            nav && getComputedStyle(nav).position === "fixed"
              ? nav.getBoundingClientRect().top
              : innerHeight;
          return (
            r.height >= 44 &&
            r.width >= 44 &&
            r.top >= 7 &&
            r.bottom + 7 <= bottom &&
            el.matches(":focus-visible") &&
            document.documentElement.scrollWidth <= innerWidth
          );
        }),
      ).toBe(true);
      expect(await panel.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
    }
    await silent(page);
  });
}
