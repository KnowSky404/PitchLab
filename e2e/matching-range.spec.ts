import { expect, test } from "@playwright/test";

for (const en of [false, true]) {
  test(`matching range accepts decimal pitches and explains reversed bounds (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    if (en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "en"));
    await page.setViewportSize({ width: 375, height: 740 });
    await page.goto("/matching");
    const source = page.getByLabel(en ? "Target source" : "目标来源");
    const low = page.getByLabel(en ? "Comfortable minimum" : "舒适下限");
    const high = page.getByLabel(en ? "Comfortable maximum" : "舒适上限");
    const start = page.getByRole("button", { name: en ? "Start microphone" : "开启麦克风" });
    await source.selectOption("random");
    await low.fill("220.5");
    await high.fill("261.63");
    await expect(start).toBeEnabled();
    for (const field of [low, high])
      expect(await field.evaluate((el: HTMLInputElement) => el.checkValidity())).toBe(true);

    await low.fill("64.9");
    await expect(start).toBeDisabled();
    expect(await low.evaluate((el: HTMLInputElement) => el.validity.rangeUnderflow)).toBe(true);
    await low.fill("220.5");
    await high.fill("196.5");
    await expect(start).toBeDisabled();
    const message = en
      ? "The minimum frequency must be less than or equal to the maximum."
      : "舒适下限不能高于舒适上限。";
    await expect(page.getByRole("alert").filter({ hasText: message })).toBeVisible();
    for (const field of [low, high]) {
      await expect(field).toHaveAttribute("aria-invalid", "true");
      await expect(field).toHaveAccessibleDescription(message);
    }

    await high.fill("220.5");
    await expect(start).toBeEnabled();
    await expect(page.getByText(message)).toHaveCount(0);
    for (const field of [low, high])
      await expect(field).not.toHaveAttribute("aria-invalid", "true");
    await source.selectOption("set");
    const targets = page.getByLabel(en ? "Targets, comma-separated" : "目标集合");
    await targets.fill("220.5");
    await expect(start).toBeEnabled();
    await low.fill("230");
    await expect(page.getByRole("alert").filter({ hasText: message })).toBeVisible();
    await expect(start).toBeDisabled();
    await low.fill("220.5");
    await targets.fill("221");
    await expect(start).toBeDisabled();
    await expect(page.getByText(message)).toHaveCount(0);
  });
}
