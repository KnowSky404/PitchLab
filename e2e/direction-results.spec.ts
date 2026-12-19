import { expect, test } from "@playwright/test";

for (const [mode, count] of [
  ["练习", 10],
  ["测评", 20],
] as const) {
  test(`${mode} keeps the final score visible when only the completion write fails`, async ({
    page,
  }) => {
    await page.addInitScript(() => {
      const put = IDBObjectStore.prototype.put;
      IDBObjectStore.prototype.put = function (value, ...keys) {
        if (this.name === "sessions" && value.status === "completed")
          throw new DOMException("full", "QuotaExceededError");
        return put.call(this, value, ...keys);
      };
    });
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    await page.goto("/direction");
    await button(`${mode}模式`).click();
    await button(`开始${mode}`).click();
    for (let i = 0; i < count; i++) {
      if (i) await button("播放下一题").click();
      await expect(page.locator(".summary")).toHaveCount(0);
      await button("更高").click();
    }
    await expect(page.getByRole("alert")).toContainText("空间不足");
    await expect(page.getByText("训练结果未保存")).toBeVisible();
    // Balanced pairs guarantee half correct when always answering higher.
    await expect(page.locator(".summary")).toContainText(`答对 ${count / 2} / ${count}`);
    await expect(page.locator(".summary")).toContainText("50%");
    await button("重新选择").click();
    await expect(page.locator(".summary")).toHaveCount(0);
    await page.goto("/history");
    await expect(page.locator("summary")).toContainText("未完成");
  });
}
