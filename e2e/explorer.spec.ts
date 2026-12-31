import { traverse } from "./keyboardTraversal";
import { expect, test } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";

test.use({ hasTouch: true });

for (const en of [false, true]) {
  test(`Explorer keeps all twelve notes reachable and in tune at narrow widths (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    await muteAndObserve(page);
    await page.addInitScript(
      (lang) => localStorage.setItem("pitchlab.language", lang),
      en ? "en" : "zh-CN",
    );
    await page.emulateMedia({ colorScheme: en ? "dark" : "light" });
    await page.goto("/explorer");
    const keys = page.locator(".keyboard button");
    const up = page.getByRole("button", { name: en ? "Octave up" : "升高八度" });
    const down = page.getByRole("button", { name: en ? "Octave down" : "降低八度" });
    const stop = page.getByRole("button", { name: en ? "Stop" : "停止", exact: true });
    await expect(keys).toHaveCount(12);
    await expect(keys.locator("span")).toHaveCount(12);
    expect(await keys.locator("kbd").allTextContents()).toEqual([..."AWSEDFTGYHUJ"]);
    async function tabThroughNotes() {
      await up.focus();
      for (const key of await keys.all()) {
        await traverse(page);
        await expect(key).toBeFocused();
        expect(
          await key.evaluate((el) => {
            const { x, y, width, height } = el.getBoundingClientRect();
            return (
              el.contains(document.elementFromPoint(x + width / 2, y + height / 2)) &&
              getComputedStyle(el).outlineStyle !== "none"
            );
          }),
        ).toBe(true);
      }
    }
    // 1280px at 400% zoom leaves 320 CSS pixels. Also exercise smaller windows.
    for (const width of [1280, 480, 479, 390, 380, 379, 320, 308, 307, 260, 259, 210, 209, 160]) {
      await page.setViewportSize({ width, height: 420 });
      expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBe(width);
      const clipped = await page.locator("main button").evaluateAll((buttons) =>
        buttons
          .filter((button) => {
            const rect = button.getBoundingClientRect();
            return (
              rect.width < 44 ||
              rect.height < 44 ||
              button.scrollWidth > button.clientWidth + 1 ||
              button.scrollHeight > button.clientHeight + 1
            );
          })
          .map((button) => button.outerHTML),
      );
      expect(clipped, `controls at ${width}px`).toEqual([]);
      if (width === 480 || width === 1280) {
        await up.focus();
        for (const key of await keys.all()) {
          await traverse(page);
          await expect(key).toBeFocused();
          // Check both sides of every sharp even when an adjacent white key has focus.
          const covered = await page.locator(".keyboard .black").evaluateAll((sharps) =>
            sharps
              .filter((el) => {
                const { x, y, width, height } = el.getBoundingClientRect();
                return [0.2, 0.5, 0.8].some(
                  (k) => !el.contains(document.elementFromPoint(x + k * width, y + height * 0.7)),
                );
              })
              .map((el) => el.textContent),
          );
          expect(covered).toEqual([]);
        }
      }
      if (width !== 320 && width !== 160) continue;
      await tabThroughNotes();
    }
    expect(await capture(page)).toMatchObject({ tones: [], mic: 0, writes: [] });
    await keys.nth(1).tap();
    await expect(keys.nth(1)).toHaveAttribute("aria-pressed", "true");
    await expect.poll(async () => (await capture(page)).tones[0]).toBeCloseTo(277.18263, 4);
    await stop.press("Enter");
    await expect(stop).toBeDisabled();
    await page.locator('nav a[href="/train"]').press("h");
    expect((await capture(page)).tones).toHaveLength(1);
    await keys.first().focus();
    for (const extra of [
      { shiftKey: true },
      { altKey: true },
      { metaKey: true },
      { ctrlKey: true },
      { repeat: true },
      { isComposing: true },
    ]) {
      await keys.first().dispatchEvent("keydown", { key: "h", ...extra });
    }
    expect((await capture(page)).tones).toHaveLength(1);
    await page.keyboard.press("h");
    await expect(keys.nth(9)).toHaveAttribute("aria-pressed", "true");
    await expect.poll(async () => (await capture(page)).tones[1]).toBe(440);
    await up.tap();
    await expect(page.locator("main h2").first()).toContainText("A5 La · 880.00 Hz");
    await keys.nth(9).press("Enter");
    await expect.poll(async () => (await capture(page)).tones[2]).toBe(880);
    await down.tap();
    await expect(page.locator("main h2").first()).toContainText("A4 La · 440.00 Hz");
    const log = await capture(page);
    expect(log.tones).toHaveLength(3);
    expect(log).toMatchObject({ mic: 0, writes: [] });

    await page.locator('header a[href="/settings"]').press("Enter");
    await page.getByRole("checkbox", { name: /Show fixed-do|显示固定唱名/ }).uncheck();
    await page.locator('nav a[href="/train"]').press("Enter");
    await page.locator('main a[href="/explorer"]').press("Enter");
    await expect(keys).toHaveCount(12);
    await expect(keys.locator("span")).toHaveCount(0);
    for (const width of [320, 160]) {
      await page.setViewportSize({ width, height: 225 });
      await tabThroughNotes();
    }
    const quiet = await capture(page);
    expect(quiet.tones).toEqual(log.tones);
    expect(quiet.mic).toBe(0);
    expect(quiet.writes).toHaveLength(1); // Explicit change of fixed-do preference.
  });
}
