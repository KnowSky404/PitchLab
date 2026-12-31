import { expect, test, type Locator, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";
import { traverse } from "./keyboardTraversal";

async function fits(page: Page, width: number) {
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width);
  expect(
    await page
      .locator("header button, header a, main button")
      .evaluateAll((controls) =>
        controls
          .filter(
            (el) =>
              el.getClientRects().length &&
              (el.getBoundingClientRect().width < 44 || el.getBoundingClientRect().height < 44),
          )
          .map((el) => el.textContent),
      ),
  ).toEqual([]);
}

async function hit(control: Locator) {
  await expect(control).toBeFocused();
  expect(
    await control.evaluate((el) => {
      const r = el.getBoundingClientRect();
      return [r.top + 2, r.y + r.height / 2, r.bottom - 2].every((y) =>
        el.contains(document.elementFromPoint(r.x + r.width / 2, y)),
      );
    }),
  ).toBe(true);
}

async function center(control: Locator) {
  return control.evaluate((el) => {
    const r = el.getBoundingClientRect();
    return r.top + r.height / 2;
  });
}

for (const path of ["adaptive", "notes", "distance", "intervals", "compare", "beat", "patterns"]) {
  test(`${path} keeps the choices in place and restores the catalog without restarting`, async ({
    page,
  }) => {
    await muteAndObserve(page);
    await page.setViewportSize({ width: 320, height: 568 });
    await page.emulateMedia({ colorScheme: "dark", reducedMotion: "reduce" });
    await page.goto("/train");
    const entry = page.locator(`main a[href="/${path}"]`);
    await entry.press("Enter");
    const start = page.getByRole("button", { name: /Start and play/ });
    await expect(start).toBeEnabled();
    await page.setViewportSize({ width: 160, height: 360 });
    await fits(page, 160);
    expect((await capture(page)).tones).toEqual([]);
    await page.setViewportSize({ width: 320, height: 568 });
    await start.press("Enter");
    const slots = page.locator(".answer-slots");
    const answer = slots.getByRole("button").first();
    await expect(answer).toBeDisabled();
    await expect(page.getByRole("navigation")).toHaveCount(0);
    await expect(page.getByRole("link", { name: "Exit to Home" })).toBeVisible();
    await expect(answer).toBeEnabled();
    await fits(page, 320);
    await traverse(page);
    await expect(answer).toBeFocused();
    const position = await center(answer);
    await page.keyboard.press("Enter");
    const next = page.getByRole("button", { name: "Play next", exact: true });
    await expect(next).toBeEnabled();
    expect(Math.abs((await center(slots.locator("span").first())) - position)).toBeLessThanOrEqual(
      8,
    );
    await fits(page, 320);
    await page.setViewportSize({ width: 160, height: 360 });
    await fits(page, 160);
    await traverse(page);
    await hit(next);
    await traverse(page);
    await hit(page.locator(".turn-actions .ghost"));
    await traverse(page, "backward");
    await hit(next);
    await page.keyboard.press("Enter");
    await expect(answer).toBeDisabled();
    await page.getByRole("button", { name: "Back", exact: true }).click();
    await expect(entry).toBeFocused();
    const log = await capture(page);
    await page.goForward();
    await expect(start).toBeEnabled();
    expect((await capture(page)).tones).toEqual(log.tones);
    expect((await capture(page)).mic).toBe(0);
  });
}

for (const mode of ["Practice", "Assessment"]) {
  test(`${mode} repeats by explicit gesture and retires the previous review`, async ({ page }) => {
    await muteAndObserve(page);
    await page.setViewportSize({ width: 320, height: 568 });
    await page.goto("/");
    await page.getByRole("link", { name: "Training setup" }).click();
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    const count = mode === "Practice" ? 10 : 20;
    if (count === 20) await button("Assessment mode").click();
    await button("25 cents").click();
    await button(`Start ${mode}`).click();
    for (let i = 0; i < count; i++) {
      if (i) await button("Play next").click();
      if (i === count - 1) await button("Higher").dblclick({ delay: 60 });
      else await button("Higher").click();
    }
    await expect(page.getByRole("navigation")).toBeVisible();
    await expect(page.locator(".direction-result")).toContainText("25 cents");
    await button("Review this round").click();
    await expect(page.locator("#round-review tbody tr")).toHaveCount(count);
    const before = await capture(page);
    expect(before.tones.length).toBe(count * 2);
    await button(count === 10 ? "Practice again" : "Repeat assessment").dblclick({ delay: 60 });
    await expect(button("Higher")).toBeEnabled();
    await expect(page.locator("#round-review")).toHaveCount(0);
    await expect(page.locator("main")).toContainText(`Trial 1 / ${count} trials`);
    await expect(page.locator("main")).not.toContainText(/Hz|correct|accuracy/i);
    if (count === 20) await expect(page.locator("main")).not.toContainText(/Replay/i);
    expect((await capture(page)).tones).toHaveLength(count * 2 + 2);
    await button("End session").click();
    await expect(button("Review this round")).toHaveCount(0);
    await expect(page.getByRole("navigation")).toBeVisible();
  });
}

for (const width of [160, 320]) {
  test(`keyboard replay keeps choices reachable at ${width}px`, async ({ page }) => {
    await muteAndObserve(page);
    await page.setViewportSize({ width, height: 360 });
    await page.goto("/distance");
    await page.getByRole("button", { name: /Start and play/ }).press("Enter");
    const first = page.getByRole("button", { name: "First pair" });
    await expect(first).toBeEnabled();
    const replay = page.getByRole("button", { name: /Replay/ });
    await replay.press("Enter");
    await expect(first).toBeEnabled();
    await traverse(page);
    await hit(first);
    expect((await capture(page)).tones).toHaveLength(8);
  });
}
