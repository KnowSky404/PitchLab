import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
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
  await expect(panel).toContainText("The link selects only the pitch gap");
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
  await link(page, "Home").click();
  await expect(panel.locator("dd")).toHaveText(["9/10 Below goal", "10/10 Goal met"]);
  await expect(panel).toContainText("At least 10 correct out of 10");
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=200");
  await link(page, "Training setup").click();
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
  await link(page, "记录").click();
  await page.locator("summary").first().click();
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "删除记录", exact: true }).click();
  await expect(page.locator("summary")).toHaveCount(1);
  await link(page, "首页").click();
  await expect(panel).toContainText("目前只有一组");
  await expect(panel).toContainText("只选择音高差");
  await expect(panel.locator("dd")).toHaveText(["9/10 达标"]);
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=700");
  await link(page, "记录").click();
  page.once("dialog", (d) => d.accept());
  await page.getByLabel("导入 JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(
      JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [removed] }),
    ),
  });
  await expect(page.getByText("导入完成")).toBeVisible();
  await link(page, "首页").click();
  await expect(panel.locator("dd")).toHaveText(["10/10 达标", "9/10 达标"]);
  await expect(panel.getByRole("link")).toHaveAttribute("href", "/direction?level=400");
});

async function importRound(page: Page, row: ReturnType<typeof round>) {
  page.once("dialog", (d) => d.accept());
  await page.getByLabel("Import JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(JSON.stringify({ schemaVersion: 1, exportVersion: 1, sessions: [row] })),
  });
}

async function failRefresh(page: Page) {
  await page.evaluate(() => {
    const getAll = IDBObjectStore.prototype.getAll;
    IDBObjectStore.prototype.getAll = function (...args) {
      if (this.name === "sessions" && this.transaction.mode === "readonly") {
        IDBObjectStore.prototype.getAll = getAll;
        throw Error("synthetic");
      }
      return getAll.apply(this, args);
    };
  });
}

// Defer only delivery of one IndexedDB result, keeping the actual request intact.
async function holdRead(page: Page, mode: "readonly" | "readwrite", label = "held") {
  await page.evaluate(
    ({ mode, label }) => {
      const getAll = IDBObjectStore.prototype.getAll;
      IDBObjectStore.prototype.getAll = function (...args) {
        const request = getAll.apply(this, args);
        if (this.name === "sessions" && this.transaction.mode === mode) {
          IDBObjectStore.prototype.getAll = getAll;
          request.addEventListener(
            "success",
            (event) => {
              event.stopImmediatePropagation();
              window.addEventListener(
                `resume-${label}`,
                () => request.dispatchEvent(new Event("success")),
                { once: true },
              );
              document.body.dataset[label] = "yes";
            },
            { once: true },
          );
        }
        return request;
      };
    },
    { mode, label },
  );
  return () =>
    page.evaluate((label) => {
      window.dispatchEvent(new Event(`resume-${label}`));
    }, label);
}

async function stored(page: Page) {
  return page.evaluate(async () => {
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open("pitchlab");
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    const tx = db.transaction(["sessions", "settings"]);
    const rows = tx.objectStore("sessions").getAll();
    const settings = tx.objectStore("settings").get("user");
    await new Promise<void>((resolve, reject) => {
      tx.oncomplete = () => resolve();
      tx.onabort = () => reject(tx.error);
    });
    db.close();
    return { rows: rows.result, settings: settings.result };
  });
}

test("a return during a pending read rechecks the matched History route before display", async ({
  page,
  context,
}) => {
  await context.addInitScript(() =>
    Object.defineProperty(window, "BroadcastChannel", { value: undefined }),
  );
  await seed(page, [round(2, 9), round(1, 10)]);
  const other = await context.newPage();
  await other.goto("/history");
  await other.locator("summary").first().click();
  await page.goto("/History/");
  await expect(page.locator("summary")).toHaveCount(2);
  const resume = await holdRead(page, "readonly");
  const focus = () => page.evaluate(() => window.dispatchEvent(new Event("focus")));
  await focus();
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  other.once("dialog", (d) => d.accept());
  await other.getByRole("button", { name: "Delete session" }).click();
  await expect(other.locator("summary")).toHaveCount(1);
  await focus();
  await expect(page.locator("main details")).toHaveCount(0);
  await resume();
  await expect(page.locator("summary")).toHaveCount(1);
  await expect(page.locator("summary")).toContainText("100%");
  await silent(page);
});

test("a pending review hides every selection but permits a fresh full backup", async ({ page }) => {
  const kept = round(1, 10);
  await seed(page, [round(2, 9), kept]);
  await link(page, "Records").click();
  await page.locator("summary").first().click();
  const resume = await holdRead(page, "readonly");
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Delete session" }).click();
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await expect(page.locator(".exports")).toContainText("Refreshing history");
  await expect(page.locator("main details, .trend")).toHaveCount(0);
  await expect(page.locator(".exports > button:disabled")).toHaveCount(4);
  await expect(page.getByLabel("Import JSON")).toBeEnabled();
  const file = page.waitForEvent("download");
  await page.getByRole("button", { name: "Export JSON", exact: true }).press("Enter");
  expect(JSON.parse(readFileSync(await (await file).path(), "utf8")).sessions).toEqual([kept]);
  await resume();
  await expect(page.locator("summary")).toHaveCount(1);
  await expect(page.getByRole("button", { name: "Selected JSON" })).toBeEnabled();
  expect((await capture(page)).writes).toEqual(["pitchlab"]);
});

test("a full backup read started before deletion cannot download the retired snapshot", async ({
  page,
}) => {
  const kept = round(1, 10);
  await seed(page, [round(2, 9), kept]);
  await link(page, "Records").click();
  await page.locator("summary").first().click();
  const downloads: string[] = [];
  page.on("download", (file) => downloads.push(file.suggestedFilename()));
  const full = page.getByRole("button", { name: "Export JSON", exact: true });
  const resume = await holdRead(page, "readonly");
  await full.press("Enter");
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Delete session" }).click();
  await expect(page.locator("summary")).toHaveCount(1);
  await resume();
  const file = page.waitForEvent("download");
  await full.press("Enter");
  expect(JSON.parse(readFileSync(await (await file).path(), "utf8")).sessions).toEqual([kept]);
  await expect(page.locator("summary")).toHaveCount(1);
  expect(downloads).toEqual(["pitchlab-v1.json"]);
  expect((await capture(page)).writes).toEqual(["pitchlab"]);
});

test("a retired export read cannot start a late download", async ({ page }) => {
  await seed(page, [round(1, 9)]);
  await link(page, "Records").click();
  const resume = await holdRead(page, "readonly");
  const downloads: string[] = [];
  page.on("download", (file) => downloads.push(file.suggestedFilename()));
  await page.getByRole("button", { name: "Selected JSON" }).press("Enter");
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await expect(page.locator(".exports")).toContainText("Reload the page");
  await resume();
  await link(page, "Home").click();
  await expect(advice(page)).toContainText("Reload the page");
  await silent(page);
  expect(downloads).toEqual([]);
});

test("advice waits for the committed deletion to be reflected in history", async ({ page }) => {
  const remaining = round(1, 10);
  await seed(page, [round(2, 9), remaining]);
  const { settings } = await stored(page);
  await page.locator("summary").first().click();
  const resume = await holdRead(page, "readonly");
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Delete session", exact: true }).click();
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await expect(advice(page)).toContainText("Refreshing practice records");
  await expect(page.locator("main details, .stats, .trend")).toHaveCount(0);
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  await resume();
  await expect(advice(page).locator("dd")).toHaveText(["10/10 Goal met"]);
  await expect(advice(page).locator("a")).toHaveCount(1);
  expect(await stored(page)).toEqual({ rows: [remaining], settings });
  expect((await capture(page)).writes).toEqual(["pitchlab"]);
});

test("a late read keeps the goal and volume chosen while it was pending", async ({ page }) => {
  const remaining = round(1, 9);
  await seed(page, [round(2, 10), remaining]);
  const { settings } = await stored(page);
  await page.locator("summary").first().click();
  const resume = await holdRead(page, "readonly");
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Delete session", exact: true }).click();
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await link(page, "Settings").click();
  await page.getByLabel("Practice goal").selectOption("100");
  await page
    .locator("main")
    .getByRole("slider", { name: /Master volume/ })
    .press("ArrowLeft");
  const expected = { rows: [remaining], settings: { ...settings, target: 100, volume: 34 } };
  await expect.poll(() => stored(page)).toEqual(expected);
  await link(page, "Home").click();
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  await resume();
  await expect(advice(page)).toContainText("Current goal 100%");
  await expect(advice(page).locator("dd")).toHaveText(["9/10 Below goal"]);
  await advice(page).getByRole("link").click();
  await expect(page.locator(".setup")).toContainText("34%");
  expect(await stored(page)).toEqual(expected);
  expect((await capture(page)).writes).toEqual(["pitchlab", "pitchlab", "pitchlab"]);
});

test("a late deletion read cannot replace the newer imported snapshot", async ({ page }) => {
  await seed(page, [round(2, 9), round(1, 10)]);
  await page.locator("summary").first().click();
  const resume = await holdRead(page, "readonly");
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Delete session", exact: true }).click();
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await link(page, "Records").click();
  await importRound(page, round(3, 7));
  await expect(page.getByText("Import complete")).toBeVisible();
  await link(page, "Home").click();
  const pair = ["7/10 Below goal", "10/10 Goal met"];
  await expect(advice(page).locator("dd")).toHaveText(pair);
  const current = await stored(page);
  await resume();
  await page.evaluate(
    () =>
      new Promise<void>((resolve) =>
        requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
      ),
  );
  await expect(advice(page).locator("dd")).toHaveText(pair);
  expect((await capture(page)).writes).toEqual(["pitchlab", "pitchlab"]);
  expect(await stored(page)).toEqual(current);
});

for (const newer of ["pending", "failed", "published"]) {
  test(`import follows a newer ${newer} history read after leaving the page`, async ({ page }) => {
    await muteAndObserve(page);
    await page.goto("/history");
    const input = page.getByLabel("Import JSON");
    const status = page.locator(".exports [role=status]");
    await expect(input).toBeEnabled();
    const older = await holdRead(page, "readonly", "older");
    await importRound(page, round(1, 9));
    await expect(page.locator("body")).toHaveAttribute("data-older", "yes");
    await openTrain(page);
    await link(page, "Pitch Direction").click();
    await page.getByRole("button", { name: "Start Practice" }).click();
    await expect(page.getByRole("button", { name: "Higher", exact: true })).toBeEnabled();
    if (newer === "failed") await failRefresh(page);
    const resume = newer === "pending" ? await holdRead(page, "readonly", "newer") : undefined;
    // Back directly to the originating Records entry, skipping Train. A second
    // navigation would dismiss the failed abandon refresh before this assertion.
    await page.evaluate(() => history.go(-2));
    await expect(page).toHaveURL("/history");
    if (resume) await expect(page.locator("body")).toHaveAttribute("data-newer", "yes");
    else if (newer === "failed") await expect(page.getByRole("alert")).toContainText(/reload/i);
    else await expect(page.locator("main details")).toHaveCount(2);
    const before = await stored(page);
    expect(before.rows).toHaveLength(2);
    const writes = (await capture(page)).writes;
    await older();
    if (resume) {
      await page.evaluate(
        () =>
          new Promise<void>((resolve) =>
            requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
          ),
      );
      await expect(status).toHaveText("Importing sessions…");
      await expect(input).toBeDisabled();
      await resume();
    }
    if (newer === "failed") {
      await expect(status).toContainText("Import committed. History failed to refresh.");
      await expect(page.locator("main details")).toHaveCount(0);
    } else {
      await expect(status).toHaveText("Import complete");
      await expect(page.locator("main details")).toHaveCount(2);
    }
    await expect(input).toBeEnabled();
    expect((await capture(page)).writes).toEqual(writes);
    expect(await stored(page)).toEqual(before);
  });
}

test("a failed history refresh after import suppresses stale advice until reload", async ({
  page,
}) => {
  await seed(page, [round(1, 10)]);
  await link(page, "Records").click();
  await failRefresh(page);
  await importRound(page, round(2, 9));
  await expect(page.getByRole("status").filter({ hasText: "Import committed." })).toContainText(
    "History failed to refresh. Reload the page",
  );
  await expect(page.getByText(/Import failed/)).toHaveCount(0);
  await expect(page.locator("main details, .trend")).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Selected JSON" })).toBeDisabled();
  await link(page, "Home").click();
  await expect(advice(page)).toContainText("Reload the page");
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  const committed = await stored(page);
  await link(page, "Records").click();
  await importRound(page, round(2, 9));
  await expect(page.getByText("Import complete")).toBeVisible();
  await link(page, "Home").click();
  await expect(advice(page)).toContainText("Reload the page");
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  expect((await capture(page)).writes).toEqual(["pitchlab", "pitchlab"]);
  expect(await stored(page)).toEqual(committed);
  await page.reload();
  await expect(advice(page).locator("dd")).toHaveText(["9/10 Goal met", "10/10 Goal met"]);
  expect(await stored(page)).toEqual(committed);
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
  const committed = await stored(page);
  // The stale row and its delete action are no longer reachable. Exercise
  // the same stale-review rejection via Settings, without trusting the list.
  await expect(page.locator("main details, .stats, .trend")).toHaveCount(0);
  await expect(page.getByRole("button", { name: "Delete session" })).toHaveCount(0);
  await link(page, "Settings").click();
  const resume = await holdRead(page, "readwrite");
  page.once("dialog", (d) => d.accept());
  await page.getByRole("button", { name: "Clear history", exact: true }).click();
  await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
  await link(page, "Home").click();
  await expect(page.getByRole("alert")).toHaveCount(0);
  await expect(advice(page)).toContainText("Reload the page");
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  await resume();
  await expect(page.getByRole("alert")).toContainText("Deletion did not complete");
  await expect(advice(page).locator("dd, a")).toHaveCount(0);
  expect((await capture(page)).writes).toEqual(["pitchlab", "pitchlab"]);
  expect(await stored(page)).toEqual(committed);
  await page.reload();
  await expect(advice(page).locator("dd")).toHaveText(["10/10 Goal met"]);
  expect(await stored(page)).toEqual(committed);
  await silent(page);
});

for (const english of [false, true]) {
  test(`smallest preset and short keyboard layout (${english ? "en" : "zh"})`, async ({ page }) => {
    await page.emulateMedia({ colorScheme: english ? "dark" : "light" });
    const rows = [round(2, 10, 10, 26), round(1, 9, 10, 26)].map((row) => ({
      ...row,
      protocol: { ...row.protocol, minHz: 109.12345678901234, maxHz: 880.1234567890123 },
    }));
    await seed(page, rows, english ? "en" : "zh-CN");
    const panel = advice(page),
      action = panel.getByRole("link");
    await expect(panel).toContainText(english ? "smallest preset" : "最小预设");
    await expect(panel).toContainText(english ? "custom frequency range" : "自定频率范围");
    await expect(panel).toContainText("26%");
    await expect(action).toHaveAttribute("href", "/direction?level=10");
    for (const width of [320, 160]) {
      await page.setViewportSize({ width, height: 360 });
      await page.locator(".lower summary").last().focus();
      await traverse(page);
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
    const before = await stored(page);
    await action.press("Enter");
    await expect(page.locator(".setup")).toContainText("35%");
    expect(await stored(page)).toEqual(before);
    await silent(page);
  });
}

test("Home opens the latest completed assessment beyond the three most recent sessions", async ({
  page,
}) => {
  await seed(page, [
    round(1, 18, 100, 35, "assessment"),
    round(2, 13, 700, 35, "assessment"),
    round(3, 10),
    round(4, 9),
    round(5, 8),
  ]);
  const review = page.getByRole("button", { name: "Review assessment" });
  const latest = page.locator("details[open]");
  await expect(page.locator(".lower summary")).toHaveCount(3);
  for (const width of [1280, 375, 320, 160]) {
    await page.setViewportSize({ width, height: 568 });
    await review.press("Enter");
    await expect(latest.locator("summary")).toBeFocused();
    await expect(latest.locator("summary")).toContainText("700 cents");
    await expect(latest.locator(".summary")).toContainText("13 / 20");
    await expect(latest.locator("tbody tr")).toHaveCount(20);
    expect(await page.evaluate(() => document.documentElement.scrollWidth), String(width)).toBe(
      width,
    );
    await latest.locator("summary").press("Enter");
    await expect(latest).toHaveCount(0);
  }
  await silent(page);
});

for (const notifications of [true, false]) {
  test(`filtered disclosures on Back after deletion (notifications ${notifications})`, async ({
    page,
    context,
  }) => {
    if (!notifications)
      await context.addInitScript(() =>
        Object.defineProperty(window, "BroadcastChannel", { value: undefined }),
      );
    await seed(page, [round(1, 10, 700, 35, "assessment")]);
    await page.setViewportSize({ width: 320, height: 568 });
    await link(page, "Records").click();
    const protocol = page.getByRole("combobox", { name: "Protocol" });
    await protocol.selectOption("pitch-direction");
    await page.locator("summary").press("Enter");
    await expect(page.locator("details[open] tbody tr")).toHaveCount(20);
    await link(page, "Settings").click();
    await page.goBack();
    await expect(protocol).toHaveValue("pitch-direction");
    await expect(page.locator("details[open] tbody tr")).toHaveCount(20);
    await page.setViewportSize({ width: 160, height: 420 });
    expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(160);
    await link(page, "Settings").click();
    const other = await context.newPage();
    await other.goto("/history");
    await other.locator("summary").click();
    other.once("dialog", (d) => d.accept());
    await other.getByRole("button", { name: "Delete session", exact: true }).click();
    await expect(other.locator("summary")).toHaveCount(0);
    await page.goBack();
    await expect(protocol).toHaveValue("pitch-direction");
    if (notifications) await expect(page.getByText(/History could not be verified/)).toBeVisible();
    await expect(protocol.locator("option:checked")).toContainText(
      notifications ? "Unverified" : "No records",
    );
    await expect(page.locator("details")).toHaveCount(0);
    await link(page, "Home").click();
    await expect(page.getByRole("button", { name: "Review assessment" })).toHaveCount(0);
    await silent(page);
  });
}

for (const move of [true, false]) {
  test(`return from suggested interval waits for verified Home without stealing focus (move ${move})`, async ({
    page,
  }) => {
    await seed(page, [round(1, 9)]);
    const suggestion = advice(page).getByRole("link");
    await suggestion.press("Enter");
    await expect(page).toHaveURL(/direction\?level=/);
    const resume = await holdRead(page, "readonly");
    await page.goBack();
    await expect(page.locator("body")).toHaveAttribute("data-held", "yes");
    await expect(suggestion).toHaveCount(0);
    const volume = page.getByRole("button", { name: "Volume", exact: true });
    if (move) await volume.focus();
    await resume();
    await expect(suggestion).toBeVisible();
    await page.evaluate(
      () =>
        new Promise<void>((resolve) =>
          requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
        ),
    );
    await expect(move ? volume : suggestion).toBeFocused();
    await silent(page);
  });
}

test("three recent assessments leave earlier practice in advice and Records without duplicate rows", async ({
  page,
}) => {
  await seed(page, [
    round(1, 10),
    round(2, 17, 700, 35, "assessment"),
    round(3, 19, 700, 35, "assessment"),
    round(4, 20, 700, 35, "assessment"),
  ]);
  await expect(advice(page)).toContainText("10/10");
  await expect(page.locator("main .record-row")).toHaveCount(3);
  for (const view of ["Home", "Records"]) {
    if (view === "Records") await link(page, "View all").click();
    const scores = page.locator(".record-row summary .record-score");
    await expect(scores).toHaveCount(view === "Home" ? 3 : 4);
    for (const width of [375, 320, 160]) {
      await page.setViewportSize({ width, height: 568 });
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width);
      expect(
        await scores.evaluateAll((els) =>
          els.every((el) => {
            const r = document.createRange();
            r.selectNodeContents(el);
            return (
              r.getClientRects().length === 1 && el.getBoundingClientRect().right <= innerWidth
            );
          }),
        ),
      ).toBe(true);
    }
  }
  await page.getByRole("combobox", { name: "Mode", exact: true }).selectOption("practice");
  await expect(page.locator(".record-row summary")).toHaveCount(1);
  await expect(page.locator(".record-row summary")).toContainText("100%");
  await silent(page);
});
