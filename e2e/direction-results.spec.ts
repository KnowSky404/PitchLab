import { traverse } from "./keyboardTraversal";
import { expect, test, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";

for (const en of [false, true]) {
  test(`overview and direction controls reflow at high zoom (${en ? "en" : "zh"})`, async ({
    page,
  }) => {
    await page.emulateMedia({ colorScheme: en ? "dark" : "light" });
    if (en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "en"));
    await page.goto("/");
    const start = page.getByRole("link", { name: en ? "Training setup" : "模式与难度" });
    await expect(start).toBeVisible();
    await expect(page.locator("html")).toHaveAttribute("data-theme", en ? "dark" : "light");
    async function checkTargets() {
      // A 320px window at 200% browser zoom has 160 CSS pixels available.
      for (const width of [320, 160]) {
        await page.setViewportSize({ width, height: 360 });
        const small = await page
          .locator("header .icon, nav a, main a, main button")
          .evaluateAll((els) =>
            els
              .filter((el) => {
                const r = el.getBoundingClientRect();
                return r.width < 44 || r.height < 44;
              })
              .map((el) => el.outerHTML),
          );
        expect(small).toEqual([]);
        expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
          true,
        );
      }
    }
    await checkTargets();
    await start.click();
    await expect(
      page.getByRole("button", { name: en ? "Start Practice" : "开始练习" }),
    ).toBeVisible();
    await checkTargets();
  });
}

for (const correct of [false, true]) {
  test(`practice summary precedes a separately labelled ${correct ? "correct" : "incorrect"} last answer`, async ({
    page,
  }) => {
    await page.setViewportSize({ width: 320, height: 360 });
    await page.goto("/");
    await page.getByRole("link", { name: "模式与难度" }).click();
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    await button("开始练习").click();
    let hits = 0;
    for (let i = 0; i < 9; i++) {
      await button("更高").click();
      const status = page.getByRole("status");
      await expect(status).toContainText(/回答正确|回答错误/);
      if ((await status.innerText()).includes("回答正确")) hits++;
      await expect(page.getByText("最后一题")).toHaveCount(0);
      await expect(page.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
      await button("播放下一题").click();
    }
    // The first nine answers reveal the remaining sign in a balanced block.
    const choice = button((hits === 4) === correct ? "更高" : "更低");
    await expect(choice).toBeEnabled();
    await choice.press("Enter");
    const title = page.getByRole("heading", { name: "练习已完成" });
    await expect(title).toBeFocused();
    await expect(title).toHaveAccessibleDescription(
      new RegExp(`答对 ${hits + Number(correct)} / 10`),
    );
    const last = page.getByRole("status");
    await expect(last.getByRole("heading", { name: "最后一题" })).toBeVisible();
    await expect(last).toContainText(correct ? "回答正确" : "回答错误");
    await expect(page.locator("main")).toContainText(/正确率.*答对.*最后一题/s);
    await expect(page.locator(".direction-result .feedback + p")).toHaveText(
      `想试试的话，在舒适范围内轻轻往${hits === 4 ? "上" : "下"}哼，只模仿方向，不用唱到原音，不舒服就停下。`,
    );
    await expect(page.getByText("训练结果已保存")).toBeVisible();
    await traverse(page);
    await expect(button("再练一组")).toBeFocused();
    await traverse(page);
    await expect(button("本组详情")).toBeFocused();
    await traverse(page);
    await expect(button("重新选择")).toBeFocused();
    await expect(button("重新选择")).toBeInViewport({ ratio: 1 });
    expect(
      await button("重新选择").evaluate((el) => {
        const rect = el.getBoundingClientRect();
        return el.contains(document.elementFromPoint(rect.left + 10, rect.bottom - 2));
      }),
    ).toBe(true);
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
      true,
    );
  });

  test(`English humming cue follows the played pair after a ${correct ? "correct" : "wrong"} answer`, async ({
    page,
  }) => {
    await muteAndObserve(page);
    await page.setViewportSize({ width: 160, height: 360 });
    await page.goto("/direction");
    const button = (name: string) => page.getByRole("button", { name, exact: true });
    await button("Start Practice").click();
    for (let i = 0; i < 9; i++) {
      await button("Higher").click();
      await expect(page.getByText(/gently hum/)).toHaveCount(0);
      await button("Play next").click();
    }
    await expect(button("Higher")).toBeEnabled();
    const before = await capture(page);
    expect(before.tones).toHaveLength(20);
    const rising = before.tones[19] > before.tones[18];
    await button(rising === correct ? "Higher" : "Lower").press("Enter");
    await expect(page.getByText("Results saved", { exact: true })).toBeVisible();
    await expect(page.getByRole("status").locator("strong")).toHaveText(
      correct ? "Correct" : "Incorrect",
    );
    await expect(page.locator(".direction-result .feedback + p")).toHaveText(
      `If you like, gently hum ${rising ? "upward" : "downward"} in a comfortable range without matching the notes, and stop if uncomfortable.`,
    );
    await expect(page.locator(".direction-result h2")).toBeFocused();
    await traverse(page);
    await expect(button("Practice again")).toBeFocused();
    await traverse(page);
    await expect(button("Review this round")).toBeFocused();
    await page.keyboard.press("Enter");
    await expect(page.locator("#round-review tbody tr")).toHaveCount(10);
    await traverse(page);
    await expect(page.getByRole("region", { name: "Trial details" })).toBeFocused();
    await traverse(page);
    await expect(button("Choose again")).toBeFocused();
    expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(
      true,
    );
    const after = await capture(page);
    expect(after.tones).toEqual(before.tones);
    expect(after.mic).toBe(0);
    expect(after.writes).toEqual([...before.writes, "pitchlab"]);
    await button("Choose again").click();
    await expect(page.getByText(/gently hum/)).toHaveCount(0);
  });
}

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
    if (mode === "测评") {
      await expect(page.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
      await expect(page.getByText("最后一题")).toHaveCount(0);
      await expect(page.locator("main")).not.toContainText(/回答正确|回答错误|Hz/);
      await expect(page.locator("main")).toContainText("不能确定听辨阈值");
    }
    await page.getByRole("button", { name: "关闭提示" }).click();
    await expect(page.getByRole("alert")).toHaveCount(0);
    await expect(page.getByText("训练结果未保存")).toBeVisible();
    await expect(page.locator(".summary")).toContainText("50%");
    await button("本组详情").click();
    await expect(page.locator("#round-review tbody tr")).toHaveCount(count);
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
  await page.getByRole("button", { name: "关闭提示" }).click();
  await expect(page.getByRole("alert")).toHaveCount(0);
  await expect(page.locator('main [aria-live="polite"]')).toContainText("训练记录未能刷新");
  await expect(page.locator(".summary")).toContainText("答对 5 / 10");
  await expect(page.getByText("训练结果未保存")).toHaveCount(0);
  await expect(page.locator("body")).toHaveAttribute("data-commits", "1");
  await page.getByRole("link", { name: "首页", exact: true }).click();
  const advice = page.getByRole("region", { name: "今日建议" });
  await expect(advice).toContainText("请重新加载页面后再查看建议");
  await expect(advice.locator("dd, a")).toHaveCount(0);
  await expect(page.locator("body")).toHaveAttribute("data-commits", "1");
  // A new checkpoint replaces the save message, but cannot verify the old snapshot.
  await page.getByRole("link", { name: "模式与难度" }).click();
  await page.evaluate(() => {
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function (value, ...keys) {
      if (this.name === "sessions" && value.status === "incomplete")
        throw new DOMException("full", "QuotaExceededError");
      return put.call(this, value, ...keys);
    };
  });
  const reject = await deferFailure(page, "abandoned");
  await page.getByRole("button", { name: "开始练习" }).click();
  await expect(page.getByRole("button", { name: "更高" })).toBeEnabled();
  await expect(page.getByRole("alert")).toContainText("空间不足");
  await page.getByRole("link", { name: "退出到首页" }).click();
  await expect(page.locator("body")).toHaveAttribute("data-pending", "yes");
  await expect(advice.locator("dd, a")).toHaveCount(0);
  await expect(advice).toContainText("请重新加载页面后再查看建议");
  await reject();
  await expect(page.getByRole("alert")).toContainText("未保存");
  await expect(advice.locator("dd, a")).toHaveCount(0);
  await expect(advice).toContainText("请重新加载页面后再查看建议");
  await expect(page.locator("body")).toHaveAttribute("data-commits", "1");
  await page.reload();
  await expect(advice.locator("dd")).toHaveText("5/10 未达标");
  await page.goto("/history");
  await expect(page.locator("summary")).toHaveCount(1);
  await expect(page.locator("summary")).toContainText("已完成");
});

async function deferFailure(page: Page, status: "completed" | "abandoned" | "incomplete") {
  await page.evaluate((status) => {
    const put = IDBObjectStore.prototype.put;
    IDBObjectStore.prototype.put = function (value, ...keys) {
      if (this.name !== "sessions" || value.status !== status)
        return put.call(this, value, ...keys);
      IDBObjectStore.prototype.put = put;
      // Keep the last checkpoint untouched. Hold the request until the test releases its error.
      const request = this.get(value.sessionId);
      request.addEventListener(
        "success",
        (event) => {
          event.stopImmediatePropagation();
          window.addEventListener("reject-save", () => request.dispatchEvent(new Event("error")), {
            once: true,
          });
          document.body.dataset.pending = "yes";
        },
        { once: true },
      );
      return request;
    };
  }, status);
  return () =>
    page.evaluate(async () => {
      window.dispatchEvent(new Event("reject-save"));
      await new Promise<void>((resolve) =>
        requestAnimationFrame(() => requestAnimationFrame(() => resolve())),
      );
    });
}

for (const late of [false, true]) {
  test(
    late
      ? "a delayed failure after restart cannot change the new score or save"
      : "a clean round after a failed save has no stale warning",
    async ({ page }) => {
      await page.goto("/direction");
      const reject = await deferFailure(page, "completed");
      await finishRound(page);
      await expect(page.getByText("正在保存结果…")).toBeVisible();
      await expect(page.locator("body")).toHaveAttribute("data-pending", "yes");
      if (!late) {
        await page.getByRole("button", { name: "重新选择" }).focus();
        await reject();
        await expect(page.getByText("训练结果未保存")).toBeVisible();
        await expect(page.getByRole("alert")).toBeVisible();
        await expect(page.getByRole("button", { name: "重新选择" })).toBeFocused();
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

for (const status of ["completed", "abandoned"] as const) {
  test(`History reports a delayed ${status} failure once and allows dismissal`, async ({
    page,
  }) => {
    await page.goto("/direction");
    const reject = await deferFailure(page, status);
    if (status === "completed") {
      await finishRound(page);
      await expect(page.getByText("正在保存结果…")).toBeVisible();
      await page.getByText("查看训练记录").click();
    } else {
      await page.getByRole("button", { name: "开始练习" }).click();
      await expect(page.getByRole("button", { name: "更高" })).toBeEnabled();
      await page.getByRole("link", { name: "退出到首页" }).click();
      await page.getByRole("link", { name: "记录", exact: true }).click();
    }
    await expect(page).toHaveURL(/\/history$/);
    await expect(page.locator("body")).toHaveAttribute("data-pending", "yes");
    const alert = page.getByRole("alert");
    await expect(alert).toHaveCount(0);
    await reject();
    await expect(alert).toContainText("音高辨别");
    await expect(alert).toContainText("未保存");
    await expect(alert).toHaveCount(1);
    if (status === "completed") await alert.getByRole("button", { name: "关闭提示" }).click();
    else {
      await page.getByRole("link", { name: "设置" }).click();
      await expect(page).toHaveURL(/\/settings$/);
      await expect(alert).toHaveCount(0);
      await page.getByRole("link", { name: "记录", exact: true }).click();
      await expect(page).toHaveURL(/\/history$/);
    }
    await expect(alert).toHaveCount(0);
    await page.reload();
    await expect(page.locator("summary")).toContainText("未完成");
    await expect(alert).toHaveCount(0);
  });
}

test("a successful abandon supersedes a late checkpoint error", async ({ page }) => {
  await page.goto("/direction");
  const reject = await deferFailure(page, "incomplete");
  await page.getByRole("button", { name: "开始练习" }).click();
  await expect(page.locator("body")).toHaveAttribute("data-pending", "yes");
  await page.getByRole("link", { name: "退出到首页" }).click();
  await page.getByRole("link", { name: "记录", exact: true }).click();
  await expect(page.locator("summary")).toContainText("已中止");
  await reject();
  await expect(page.getByRole("alert")).toHaveCount(0);
});
