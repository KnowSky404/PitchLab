import { expect, test, type Page } from "@playwright/test";

async function finishRound(page: Page, mode = "练习", count = 10) {
  const button = (name: string) => page.getByRole("button", { name, exact: true });
  await button(`${mode}模式`).click();
  await button(`开始${mode}`).click();
  for (let i = 0; i < count; i++) {
    if (i) await button("播放下一题").click();
    await expect(page.locator(".summary")).toHaveCount(0);
    await button("更高").click();
  }
}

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
    await finishRound(page, mode, count);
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

test("a committed result survives a failed history refresh without a second write", async ({
  page,
}) => {
  await page.goto("/direction");
  await page.getByRole("button", { name: "开始练习" }).waitFor();
  await page.evaluate(() => {
    const getAll = IDBObjectStore.prototype.getAll;
    IDBObjectStore.prototype.getAll = function (...args) {
      if (this.name === "sessions") throw new DOMException("read failed", "UnknownError");
      return getAll.apply(this, args);
    };
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function (value, ...keys) {
      if (this.name === "sessions" && value.status === "completed")
        document.body.dataset.commits = String(Number(document.body.dataset.commits ?? 0) + 1);
      return put.call(this, value, ...keys);
    };
  });
  await finishRound(page);
  await expect(page.getByRole("alert")).toContainText("训练记录刷新失败");
  await expect(page.getByText("训练结果已保存", { exact: true })).toBeVisible();
  await expect(page.getByText("训练结果未保存")).toHaveCount(0);
  await expect(page.locator("body")).toHaveAttribute("data-commits", "1");
  await page.goto("/history");
  await expect(page.locator("summary")).toHaveCount(1);
  await expect(page.locator("summary")).toContainText("已完成");
});

for (const late of [false, true]) {
  test(
    late
      ? "a delayed failure after restart cannot change the new score or save"
      : "a clean round after a failed save has no stale warning",
    async ({ page }) => {
      await page.goto("/direction");
      await page.evaluate(() => {
        const put = IDBObjectStore.prototype.put;
        IDBObjectStore.prototype.put = function (value, ...keys) {
          if (this.name !== "sessions" || value.status !== "completed")
            return put.call(this, value, ...keys);
          IDBObjectStore.prototype.put = put;
          // Keep the last checkpoint untouched. Hold the request until the test releases its error.
          const request = this.get(value.sessionId);
          request.addEventListener(
            "success",
            (event) => {
              event.stopImmediatePropagation();
              window.addEventListener(
                "reject-save",
                () => request.dispatchEvent(new Event("error")),
                { once: true },
              );
              document.body.dataset.pending = "yes";
            },
            { once: true },
          );
          return request;
        };
      });
      const reject = () =>
        page.evaluate(async () => {
          window.dispatchEvent(new Event("reject-save"));
          await new Promise<void>((resolve) =>
            requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
          );
        });
      await finishRound(page);
      await expect(page.getByText("正在保存结果…")).toBeVisible();
      await expect(page.locator("body")).toHaveAttribute("data-pending", "yes");
      if (!late) {
        await reject();
        await expect(page.getByText("训练结果未保存")).toBeVisible();
        await expect(page.getByRole("alert")).toBeVisible();
      }
      await page.getByRole("button", { name: "重新选择" }).click();
      await expect(page.getByRole("alert")).toHaveCount(0);
      await finishRound(page);
      const saved = page.getByText("训练结果已保存", { exact: true });
      await expect(saved).toBeVisible();
      if (late) await reject();
      await expect(saved).toBeVisible();
      await expect(page.getByRole("alert")).toHaveCount(0);
      await expect(page.getByText("训练结果未保存")).toHaveCount(0);
      await expect(page.locator(".summary")).toContainText("答对 5 / 10");
      await page.goto("/history");
      await expect(page.locator("summary")).toHaveCount(2);
      await expect(page.locator("summary").filter({ hasText: "已完成" })).toHaveCount(1);
      await expect(page.locator("summary").filter({ hasText: "未完成" })).toHaveCount(1);
    },
  );
}
