import { traverse } from "./keyboardTraversal";
import { expect, test } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";

for (const width of [1024, 320]) {
  test(`double-clicking Next avoids Cancel during assessment at ${width}px`, async ({ page }) => {
    await muteAndObserve(page);
    await page.setViewportSize({ width, height: 800 });
    await page.goto("/direction");
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    await button("Assessment mode").click();
    await button("Start Assessment").click();
    await button("Higher").click();
    await button("Play next").dblclick({ delay: 60 });
    await expect(page.getByText("Trial 2 / 20 trials")).toBeVisible();
    await expect(page.locator("main")).not.toContainText(/Hz|correct|Replay/i);
    await button("Cancel audio").click();
    await expect(page.getByRole("heading", { name: "Assessment Invalid" })).toBeVisible();
    expect((await capture(page)).tones).toHaveLength(4);
  });
}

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
      await traverse(page);
      await expect(higher).toBeFocused();
      await traverse(page);
      await expect(lower).toBeFocused();
    }
    if (assessment) await button("测评模式").press("Enter");
    await button(assessment ? "开始测评" : "开始练习").press("Enter");
    await reachAnswers();
    if (!assessment) {
      await traverse(page);
      await traverse(page);
      await expect(button("重播")).toBeFocused();
      await page.keyboard.press("Space");
      await reachAnswers();
    }
    await page.keyboard.press("Enter");
    const notice = assessment ? page.getByText("答案已提交，准备下一题") : page.getByRole("status");
    await expect(notice).toBeFocused();
    await traverse(page);
    await expect(button("播放下一题")).toBeFocused();
    await page.keyboard.press("Enter");
    await reachAnswers();
    await page.keyboard.press("Enter");
    await expect(notice).toBeFocused();
    await traverse(page);
    await expect(button("播放下一题")).toBeFocused();
    await page.keyboard.press("Enter");
    await button("取消播放").focus();
    await expect(higher).toBeEnabled();
    await expect(button("结束训练")).toBeFocused();
  });

  test(`narrow keyboard answers pause before Next and End (${assessment ? "assessment" : "practice"})`, async ({
    page,
  }) => {
    await muteAndObserve(page);
    await page.setViewportSize({ width: 320, height: 360 });
    await page.goto("/direction");
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    async function checkFocus(name: string) {
      const target = button(name);
      await expect(target).toBeFocused();
      expect(
        await target.evaluate((el) => {
          const { x, y, width, height } = el.getBoundingClientRect();
          return el.contains(document.elementFromPoint(x + width / 2, y + height / 2));
        }),
      ).toBe(true);
    }
    if (assessment) await button("Assessment mode").press("Enter");
    await button(assessment ? "Start Assessment" : "Start Practice").press("Enter");
    for (const width of [320, 160]) {
      await page.setViewportSize({ width, height: 360 });
      await expect(button("Higher")).toBeEnabled();
      await traverse(page);
      await expect(button("Higher")).toBeFocused();
      const answerCenter = () =>
        button("Higher").evaluate((el) => {
          const r = el.getBoundingClientRect();
          return scrollY + r.y + r.height / 2;
        });
      const before = await answerCenter();
      await page.keyboard.down("Enter");
      const notice = assessment
        ? page.getByText("Answer recorded. Ready for the next pair.")
        : page.getByRole("status");
      await expect(notice).toBeFocused();
      expect(Math.abs((await answerCenter()) - before)).toBeLessThanOrEqual(8);
      await page.keyboard.down("Enter");
      await page.keyboard.up("Enter");
      await expect(notice).toBeFocused();
      if (assessment) await expect(page.locator("main")).not.toContainText(/Hz|correct|Replay/i);
      else await expect(notice).toContainText(/correct/i);
      await traverse(page);
      await checkFocus("Play next");
      await traverse(page);
      await checkFocus("End session");
      if (width === 320) {
        await traverse(page, "backward");
        await checkFocus("Play next");
      }
      const observed = await capture(page);
      expect(observed.tones).toHaveLength(width === 320 ? 2 : 4);
      expect(observed.mic).toBe(0);
      await page.keyboard.press("Enter");
    }
    await expect(page.getByRole("heading", { name: /Stopped/ })).toBeFocused();
    expect((await capture(page)).tones).toHaveLength(4);
  });
}

for (const en of [false, true]) {
  for (const assessment of [false, true]) {
    test(`short direction viewport leaves Start and Next above navigation (${en ? "en" : "zh"}, ${assessment ? "assessment" : "practice"})`, async ({
      page,
    }) => {
      await muteAndObserve(page);
      if (!en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
      await page.setViewportSize({ width: 320, height: 568 });
      await page.goto("/direction?level=25");
      // Simulate a bottom inset in addition to the bar at normal text size.
      await page.addStyleTag({ content: "nav {padding-bottom:42px}" });
      const reach = async (name: string) => {
        const button = page.getByRole("button", { name, exact: true });
        await expect(button).toBeEnabled();
        expect(
          await button.evaluate((el) => {
            const r = el.getBoundingClientRect();
            const nav = document.querySelector("nav");
            const bar = nav?.getClientRects().length
              ? nav.getBoundingClientRect().top
              : innerHeight - 42;
            return (
              scrollY === 0 &&
              r.top >= 0 &&
              r.bottom <= bar &&
              el.contains(document.elementFromPoint(r.left + r.width / 2, r.bottom - 2))
            );
          }),
        ).toBe(true);
        return button;
      };
      if (assessment) await (await reach(en ? "Assessment mode" : "测评模式")).click();
      const start = assessment
        ? en
          ? "Start Assessment"
          : "开始测评"
        : en
          ? "Start Practice"
          : "开始练习";
      await (await reach(start)).click();
      await expect(page.getByRole("navigation")).toHaveCount(0);
      const higher = await reach(en ? "Higher" : "更高");
      const position = () =>
        higher.evaluate((el) => {
          const r = el.getBoundingClientRect();
          return r.y + r.height / 2;
        });
      const y = await position();
      await higher.click();
      await expect(higher).toBeDisabled();
      expect(Math.abs((await position()) - y)).toBeLessThanOrEqual(8);
      await (await reach(en ? "Play next" : "播放下一题")).click();
      await expect(page.getByRole("button", { name: en ? "Lower" : "更低" })).toBeEnabled();
      expect((await capture(page)).tones).toHaveLength(4);
    });
  }
}
