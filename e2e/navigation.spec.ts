import { expect, test, type Locator } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";
import { traverse } from "./keyboardTraversal";

test.use({ hasTouch: true });
test.beforeEach(async ({ page }) => muteAndObserve(page));

async function reachable(control: Locator) {
  await expect(control).toBeVisible();
  expect(
    await control.evaluate((el) => {
      const r = el.getBoundingClientRect();
      return (
        r.width >= 44 &&
        r.height >= 44 &&
        [0.1, 0.5, 0.9].every((frac) =>
          el.contains(document.elementFromPoint(r.x + r.width / 2, r.y + r.height * frac)),
        )
      );
    }),
    JSON.stringify(await control.boundingBox()),
  ).toBe(true);
}

for (const [destination, paths] of [
  ["/", [""]],
  [
    "/train",
    ["train", "direction?level=25", "adaptive", "notes", "distance", "intervals", "compare"],
  ],
  ["/train", ["control", "matching", "monitor", "explorer", "beat", "patterns"]],
  ["/history", ["history", "comparisons"]],
  ["/settings", ["settings"]],
] as const) {
  test(`direct and reloaded addresses from /${paths[0]} at high zoom`, async ({ page }) => {
    await page.setViewportSize({ width: 160, height: 420 });
    for (const path of paths) {
      await page.goto(`/${path}`);
      for (const reload of [false, true]) {
        if (reload) await page.reload();
        await expect(page.locator("main h1").first()).toBeVisible();
        await expect(page).toHaveURL(`/${path}`);
        await expect(page.locator('nav [aria-current="page"]')).toHaveAttribute(
          "href",
          destination,
        );
        await expect(page.locator("nav a")).toHaveCount(4);
        expect(await page.evaluate(() => document.documentElement.scrollWidth), path).toBe(160);
        if (path.startsWith("direction"))
          await expect(page.getByRole("button", { name: "25 cents", exact: true })).toHaveAttribute(
            "aria-pressed",
            "true",
          );
        expect(await capture(page)).toMatchObject({ tones: [], writes: [], mic: 0 });
      }
    }
  });
}

for (const en of [true, false]) {
  test(`one navigation, four destinations and keyboard return (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    if (!en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
    await page.emulateMedia({ colorScheme: en ? "light" : "dark", reducedMotion: "reduce" });
    await page.goto("/");
    const nav = page.getByRole("navigation");
    const labels = en ? ["Home", "Train", "Records", "Settings"] : ["首页", "训练", "记录", "设置"];
    const tabs = labels.map((name) => nav.getByRole("link", { name, exact: true }));
    await expect(nav.getByRole("link")).toHaveCount(4);
    for (const width of [1440, 1280, 821, 820, 390, 375, 320, 160]) {
      await page.setViewportSize({ width, height: 568 });
      const box = await nav.boundingBox();
      if (width > 820) {
        expect(box?.width).toBeGreaterThanOrEqual(64);
        expect(box?.width).toBeLessThanOrEqual(72);
        expect(box?.x).toBe(0);
      } else if (width >= 320) expect((box?.y ?? 0) + (box?.height ?? 0)).toBe(568);
      for (const tab of tabs) await reachable(tab);
    }
    await page.setViewportSize({ width: 320, height: 568 });
    await tabs[0].focus();
    await traverse(page);
    await expect(tabs[1]).toBeFocused();
    await expect(tabs[1].locator("span")).toBeVisible();
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL("/train");
    const target = page.locator('main a[href="/monitor"]');
    await target.focus();
    await target.evaluate((el) => el.scrollIntoView({ block: "center" }));
    await reachable(target);
    const top = await page.evaluate(() => scrollY);
    await page.keyboard.press("Enter");
    await expect(page).toHaveURL("/monitor");
    await expect(tabs[1]).toHaveAttribute("aria-current", "page");
    await page.getByRole("button", { name: en ? "Back" : "返回", exact: true }).tap();
    await expect(target).toBeFocused();
    await reachable(target);
    expect(Math.abs((await page.evaluate(() => scrollY)) - top)).toBeLessThanOrEqual(1);
    await page.goForward();
    await expect(page).toHaveURL("/monitor");
    await page.goBack();
    await expect(target).toBeFocused();
    await tabs[2].tap();
    await expect(page).toHaveURL("/history");
    await tabs[3].tap();
    await expect(page).toHaveURL("/settings");
    await tabs[0].tap();
    await expect(page).toHaveURL("/");
    expect(await capture(page)).toMatchObject({ tones: [], mic: 0, writes: [] });
  });
}
test("record filters survive Back but local comparison permission never does", async ({ page }) => {
  await page.goto("/history");
  const filters = page.locator(".filters");
  const mode = filters.locator("select").nth(1);
  const from = filters.locator('input[type="date"]').first();
  await mode.selectOption("assessment");
  await from.fill("2025-01-02");
  const records = page.locator('main a[href="/comparisons"]');
  await records.press("Enter");
  await expect(page.locator('nav [aria-current="page"]')).toHaveAttribute("href", "/history");
  const permission = page.getByRole("checkbox");
  await expect(permission).not.toBeChecked();
  await permission.check();
  await page.getByRole("button", { name: "Back", exact: true }).press("Enter");
  await expect(records).toBeFocused();
  await expect(mode).toHaveValue("assessment");
  await expect(from).toHaveValue("2025-01-02");
  await page.goForward();
  await expect(permission).not.toBeChecked();
  await page.goBack();
  await expect(from).toHaveValue("2025-01-02");
  await page.reload();
  await expect(from).toHaveValue("");
  expect(await capture(page)).toMatchObject({ tones: [], mic: 0, writes: [] });
});

test("return to the visible home link after brand or active exit", async ({ page }) => {
  await page.goto("/train");
  const brand = page.locator("header .brand");
  await brand.press("Enter");
  await expect(page).toHaveURL("/");
  await page.goBack();
  await expect(brand).toBeFocused();
  await page.locator('main a[href="/direction"]').press("Enter");
  await page.getByRole("button", { name: "Start Practice" }).press("Enter");
  await page.getByRole("link", { name: "Exit to Home" }).press("Enter");
  await expect(page).toHaveURL("/");
  const count = (await capture(page)).tones.length;
  await page.goBack();
  await expect(brand).toBeFocused();
  await expect(page.locator(".setup")).toBeVisible();
  expect((await capture(page)).tones.length).toBe(count);
});

test("Settings retains the existing controls, scoped comparison access and writer identity", async ({
  page,
}) => {
  await page.goto("/settings");
  for (const title of [
    "Appearance and language",
    "Audio",
    "Data and privacy",
    "Manual sync",
    "About",
  ]) {
    await expect(page.getByRole("heading", { name: title, exact: true })).toBeVisible();
  }
  await expect(page.locator("main")).toContainText("PitchLab Web · 0.5.0-beta.2");
  const local = page.locator('main a[href="/comparisons"]');
  await local.press("Enter");
  await expect(page.getByRole("checkbox")).not.toBeChecked();
  await page.goBack();
  await expect(local).toBeFocused();
  await expect(page.getByLabel("Default interval")).toBeVisible();
  await expect(page.getByRole("button", { name: "Export JSON", exact: true })).toBeVisible();
  expect(await capture(page)).toMatchObject({ tones: [], mic: 0, writes: [] });
});
