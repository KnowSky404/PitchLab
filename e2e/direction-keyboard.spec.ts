import { expect, test } from "@playwright/test";

for (const assessment of [false, true]) {
  test(`keyboard playback keeps answers in the Tab path (${assessment ? "assessment" : "practice"})`, async ({
    page,
  }) => {
    // Keep the real completion events and silence the scheduled tones.
    await page.addInitScript(() => {
      const createGain = AudioContext.prototype.createGain;
      AudioContext.prototype.createGain = function () {
        const node = createGain.call(this);
        const gain = node.gain;
        const set = gain.setValueAtTime.bind(gain);
        const ramp = gain.linearRampToValueAtTime.bind(gain);
        gain.value = 0;
        gain.setValueAtTime = (_, time) => set(0, time);
        gain.linearRampToValueAtTime = (_, time) => ramp(0, time);
        return node;
      };
    });
    await page.goto("/direction");
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    const higher = button("更高");
    const lower = button("更低");
    const question = page.getByRole("heading", { name: "第二个音更高还是更低？" });
    async function reachAnswers() {
      await expect(higher).toBeDisabled();
      await expect(higher).toBeEnabled();
      await expect(question).toBeFocused();
      await page.keyboard.press("Tab");
      await expect(higher).toBeFocused();
      await page.keyboard.press("Tab");
      await expect(lower).toBeFocused();
    }
    if (assessment) await button("测评模式").press("Enter");
    await button(assessment ? "开始测评" : "开始练习").press("Enter");
    await reachAnswers();
    if (!assessment) {
      await page.keyboard.press("Tab");
      await page.keyboard.press("Tab");
      await expect(button("重播")).toBeFocused();
      await page.keyboard.press("Space");
      await reachAnswers();
    }
    await page.keyboard.press("Enter");
    await button("播放下一题").press("Enter");
    await reachAnswers();
    await page.keyboard.press("Enter");
    await button("播放下一题").press("Enter");
    await button("取消播放").focus();
    await expect(higher).toBeEnabled();
    await expect(button("结束训练")).toBeFocused();
  });
}
