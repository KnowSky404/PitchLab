import { traverse } from "./keyboardTraversal";
import { expect, test } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";

const gaps = [
  [1200, 12],
  [700, 7],
  [400, 4],
  [200, 2],
  [100, 1],
  [50, 0.5],
  [25, 0.25],
  [10, 0.1],
] as const;

for (const en of [false, true]) {
  test(`direction setup explains the selected practice gap only (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    await muteAndObserve(page);
    if (!en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
    await page.emulateMedia({ colorScheme: en ? "light" : "dark" });
    await page.setViewportSize({ width: 320, height: 360 });
    await page.goto("/direction?level=25");
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    const group = page.getByRole("group", { name: en ? "Choose an interval" : "选择音高差" });
    const options = group.getByRole("button");
    const label = (cents: number) => `${cents} ${en ? "cents" : "音分"}`;
    const value = page.locator(".setup output");
    await expect(value).toHaveRole("status");
    await expect(value).toHaveText(en ? "25 cents = 0.25 semitones" : "25 音分 = 0.25 个半音");
    await expect(group).toHaveAccessibleDescription(
      en
        ? /equal temperament.*100 cents.*octave.*1200 cents/
        : /十二平均律.*100 音分.*半音.*1200 音分.*八度/,
    );
    await expect(page.locator(".setup")).toContainText(
      en ? "louder tone can be lower" : "声音更响，音高不一定更高",
    );
    await expect(options).toHaveText(gaps.map(([c]) => label(c)));
    await options.first().focus();
    for (const [cents, steps] of gaps) {
      const option = button(label(cents));
      await expect(option).toBeFocused();
      await page.keyboard.press("Space");
      await expect(group.getByRole("button", { pressed: true })).toHaveText(label(cents));
      await expect(value).toHaveText(
        en
          ? `${cents} cents = ${steps} ${steps === 1 ? "semitone" : "semitones"}`
          : `${cents} 音分 = ${steps} 个半音`,
      );
      await expect(option).toBeFocused();
      await traverse(page);
    }
    await expect(button(en ? "Start Practice" : "开始练习")).toBeFocused();
    for (const [width, size] of [
      [160, 100],
      [320, 200],
    ]) {
      await page.setViewportSize({ width, height: 360 });
      await page.evaluate((percent) => {
        document.documentElement.style.fontSize = `${percent}%`;
      }, size);
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
        true,
      );
      for (const mode of [en ? "Assessment mode" : "测评模式", en ? "Practice mode" : "练习模式"]) {
        expect(await button(mode).evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
      }
    }
    await button(en ? "Assessment mode" : "测评模式").press("Enter");
    await expect(value).toHaveCount(0);
    await expect(group).toHaveAccessibleDescription(
      en ? "Fewer cents mean closer pitches." : "音分越少，两个音越接近。",
    );
    await expect(options).toHaveText(gaps.map(([c]) => label(c)));
    await expect(group.getByRole("button", { pressed: true })).toHaveText(label(1200));
    await button(label(50)).press("Enter");
    await button(en ? "Practice mode" : "练习模式").press("Enter");
    await expect(group.getByRole("button", { pressed: true })).toHaveText(label(1200));
    await button(label(400)).press("Enter");
    expect(await capture(page)).toMatchObject({ tones: [], writes: [], mic: 0 });
    expect(await page.evaluate(() => "audioNow" in window)).toBe(false);
    await button(en ? "Start Practice" : "开始练习").press("Enter");
    await expect(button(en ? "Higher" : "更高")).toBeEnabled();
    await expect(page.locator("#gap-guide, .setup output")).toHaveCount(0);
    await button(en ? "End session" : "结束训练").press("Enter");
    await expect(button(en ? "Choose again" : "重新选择")).toBeVisible();
    await expect(page.locator("#gap-guide, .setup output")).toHaveCount(0);
    await button(en ? "Choose again" : "重新选择").press("Enter");
    await expect(value).toHaveText(en ? "400 cents = 4 semitones" : "400 音分 = 4 个半音");
  });
}
