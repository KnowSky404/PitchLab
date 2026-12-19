import { expect, test } from "@playwright/test";

for (const en of [false, true]) {
  test(`matching explains stable holds only in practice (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    if (en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "en"));
    await page.setViewportSize({ width: 375, height: 740 });
    await page.goto("/matching");
    await page.getByLabel(en ? "Target frequency" : "目标频率").fill("220");
    const mode = page.getByLabel(en ? "Feedback" : "反馈方式");
    const hold = page.getByLabel(en ? "Required hold" : "保持时间");
    const tolerance = page.getByLabel(en ? "Tolerance" : "允许偏差");
    const goal = page.getByText(en ? /highest and lowest pitches/ : /最高音与最低音/);
    async function check(seconds: number, cents: number) {
      const text = en
        ? `Stay within ±${cents} cents of the target for at least ${seconds} s without a break. During that hold, the highest and lowest pitches must be no more than 45 cents apart.`
        : `在目标音高 ±${cents} 音分内连续保持至少 ${seconds} 秒。这段时间内，最高音与最低音之差不能超过 45 音分。`;
      await expect(goal).toBeVisible();
      await expect(hold).toHaveAccessibleDescription(text);
      await expect(tolerance).toHaveAccessibleDescription(text);
    }
    await check(1, 100);
    await hold.selectOption("500");
    await check(0.5, 100);
    await tolerance.selectOption("25");
    await mode.selectOption("delayed");
    await check(0.5, 25);
    await mode.selectOption("unassisted");
    await expect(goal).toHaveCount(0);
    for (const field of [hold, tolerance]) await expect(field).toHaveAccessibleDescription("");
    await hold.selectOption("2000");
    await mode.selectOption("guided");
    await check(2, 25);
  });
}
