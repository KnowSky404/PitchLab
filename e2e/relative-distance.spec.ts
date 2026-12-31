import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { test, expect, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";
const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const begin = (page: Page) => page.getByRole("button", { name: /Start and play/ });
test.beforeEach(async ({ page }) => muteAndObserve(page));
test("practice presents four tones with a longer gap between pairs, keeps two exact replays, and ends without assessment", async ({
  page,
}) => {
  test.setTimeout(120000);
  await page.goto("/");
  await openTrain(page);
  await page.getByRole("link", { name: "Pitch distance practice" }).click();
  const main = page.locator("main");
  await expect(main).toContainText("crosses groups");
  await expect(main).not.toContainText(/Assessment/);
  const before = await capture(page);
  expect(before.tones).toHaveLength(0);
  await begin(page).click();
  const first = button(page, "First pair");
  await expect(first).toBeDisabled();
  let wider = 0;
  for (let i = 0; i < 8; i++) {
    if (i) await button(page, "Play next").click();
    await expect(first).toBeEnabled();
    expect(await main.ariaSnapshot()).not.toMatch(
      /Correct|Incorrect|300|700|Hz|cents|feedback|accuracy/i,
    );
    if (!i) {
      for (let j = 0; j < 2; j++) {
        await button(page, `Replay · ${j}/2`).click();
        await expect(first).toBeEnabled();
      }
      await expect(button(page, "Replay · 2/2")).toBeDisabled();
      const { tones } = await capture(page);
      expect(tones).toEqual(Array(3).fill(tones.slice(0, 4)).flat());
    }
    const { tones, onsets } = await capture(page);
    expect(tones).toHaveLength(4 * (i + 3));
    const [a, b, c, d] = tones.slice(-4);
    const measure = (x: number, y: number) => Math.round(Math.abs(1200 * Math.log2(y / x)));
    const gapA = measure(a, b),
      gapB = measure(c, d);
    expect([gapA, gapB].sort()).toEqual([300, 700]);
    const times = onsets.slice(-4);
    for (const [k, value] of [0, 0.6, 1.6, 2.2].entries())
      expect(times[k] - times[0]).toBeCloseTo(value, 8);
    if (gapA > gapB) wider++;
    await first.click();
    await expect(main.getByRole("status")).toContainText(
      gapA > gapB ? "Correct · First pair" : "Incorrect · Second pair",
    );
    await expect(main.getByRole("status")).toContainText(`First pair · ${gapA} cents`);
    await expect(main.getByRole("status")).toContainText(`Second pair · ${gapB} cents`);
  }
  expect(wider).toBe(4);
  await expect(main.getByRole("heading", { name: "Practice complete" })).toBeVisible();
  await expect(main).not.toContainText(/assessment|total|score|accuracy|save/i);
  const after = await capture(page);
  expect(after.writes).toEqual(before.writes);
  expect(after.mic).toBe(0);
  expect(new Set(after.peaks).size).toBe(1);
  expect(after.peaks).toHaveLength(40);
  await button(page, "Back to instructions").click();
  await expect(begin(page)).toBeEnabled();
});

test("interruption at any stage drops partial feedback and leaves a fresh start", async ({
  page,
}) => {
  await page.goto("/distance");
  for (const cause of ["stop", "suspend", "hidden", "volume", "route"]) {
    await begin(page).click();
    if (cause === "stop") await button(page, "Stop practice").click();
    if (cause === "suspend") {
      await expect(button(page, "First pair")).toBeEnabled();
      await page.evaluate(() =>
        (window as unknown as { suspendAudio: () => Promise<void> }).suspendAudio(),
      );
    }
    if (cause === "hidden") {
      await button(page, "First pair").click();
      await page.evaluate(() => {
        Object.defineProperty(document, "hidden", { value: true, configurable: true });
        document.dispatchEvent(new Event("visibilitychange"));
        Reflect.deleteProperty(document, "hidden");
      });
    }
    if (cause === "volume") {
      await expect(button(page, "First pair")).toBeEnabled();
      await button(page, "Volume").click();
      await page.getByRole("slider").press("ArrowRight");
      await button(page, "Volume").click();
    }
    if (cause === "route") {
      await page.getByRole("link", { name: "Exit to Home", exact: true }).click();
      await openTrain(page);
      await page.getByRole("link", { name: "Pitch distance practice" }).click();
    } else
      await expect(page.locator("main")).toContainText(
        `Unanswered · ${cause === "hidden" ? 7 : 8}`,
      );
    await expect(begin(page)).toBeEnabled();
    await expect(page.locator("main")).not.toContainText(/Correct|Incorrect|Practice complete/);
  }
});

test("Chinese keyboard navigation stays visible at 320px", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.goto("/distance");
  await page.getByRole("button", { name: /开始并播放/ }).press("Enter");
  await expect(button(page, "第一组")).toBeEnabled();
  await traverse(page);
  await expect(button(page, "第一组")).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(button(page, "播放下一题")).toBeEnabled();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "停止练习").click();
  await expect(page.locator("main")).toContainText("未作答题数 · 7");
});
