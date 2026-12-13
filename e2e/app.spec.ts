import { expect, test, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";
import type { Session } from "../src/domain/training/session";

const button = (p: Page, name: string) => p.getByRole("button", { name, exact: true });
async function backup(p: Page) {
  const download = p.waitForEvent("download");
  await button(p, "导出 JSON").click();
  const data = JSON.parse(await readFile(await (await download).path(), "utf8"));
  expect(data.exportVersion).toBe(1);
  return data.sessions as Session[];
}
test("standard assessment conceals answers and scores all twenty once", async ({ page: p }) => {
  await p.goto("/");
  await expect(p.getByText("暂无训练记录")).toBeVisible();
  await p.getByText("开始训练").click();
  await button(p, "测评模式").click();
  await button(p, "开始测评").click();
  for (let i = 1; i <= 20; i++) {
    if (i > 1) await button(p, "播放下一题").click();
    await expect(p.getByText(`第 ${i} / 20 题`)).toBeVisible();
    const higher = button(p, "更高");
    await expect(higher).toBeDisabled();
    await expect(higher).toBeEnabled();
    await expect(p.locator("main")).not.toContainText(/Hz|正确|错误|重播|[+-]1200|答对|频率/);
    await higher.click();
  }
  await expect(p.getByText("测评已完成")).toBeVisible();
  await expect(p.getByText("答对 10 / 20")).toBeVisible();
  await p.getByText("查看训练记录").click();
  await p.reload();
  await expect(p.locator("summary")).toContainText("50%");
  const [saved] = await backup(p);
  expect(saved.protocol.replay).toBe(false);
  expect(saved.trials).toHaveLength(20);
  expect(
    saved.trials.every(
      (t) =>
        t.valid &&
        t.responseTimeMs !== null &&
        t.responseTimeMs >= 0 &&
        t.replayCount === 0 &&
        t.correct === t.secondHz > t.firstHz,
    ),
  ).toBe(true);
});
test("practice replay, feedback, persistence, filter and delete", async ({ page: p }) => {
  await p.goto("/direction");
  await button(p, "开始练习").click();
  await button(p, "重播").click();
  await expect(button(p, "更低")).toBeDisabled();
  for (let i = 1; i <= 10; i++) {
    if (i > 1) await button(p, "播放下一题").click();
    await button(p, "更低").click();
    await expect(p.getByRole("status")).toContainText(/回答正确|回答错误/);
  }
  await expect(p.getByText("答对 5 / 10")).toBeVisible();
  await p.getByText("查看训练记录").click();
  await p.reload();
  await p.getByLabel("模式").selectOption("assessment");
  await expect(p.getByText("暂无训练记录")).toBeVisible();
  await button(p, "重置筛选").click();
  await p.locator("summary").click();
  await expect(p.locator("tbody tr")).toHaveCount(10);
  const [s] = await backup(p);
  expect(s.trials[0].replayCount).toBe(1);
  expect(s.summary.accuracy).toBe(0.5);
  p.once("dialog", (d) => d.accept());
  await button(p, "删除记录").click();
  await expect(p.getByText("暂无训练记录")).toBeVisible();
  await p.reload();
  await expect(p.getByText("暂无训练记录")).toBeVisible();
});
test("cancellation, rapid start, navigation, delete all", async ({ page: p }) => {
  await p.goto("/direction");
  await button(p, "开始练习").dblclick();
  await button(p, "取消播放").click();
  await expect(p.getByText("练习无效")).toBeVisible();
  await button(p, "重新选择").click();
  await button(p, "开始练习").click();
  await p.getByText("训练记录", { exact: true }).first().click();
  await expect(p.locator("summary")).toHaveCount(2);
  const rows = await backup(p);
  expect(rows.map((r) => r.status).sort()).toEqual(["abandoned", "invalid"]);
  expect(rows.every((r) => r.summary.invalid === 1 && r.summary.accuracy === null)).toBe(true);
  await p.getByLabel("设置", { exact: true }).click();
  p.once("dialog", (d) => d.accept());
  await button(p, "清空训练记录").click();
  expect(await backup(p)).toEqual([]);
});
test("settings survive refresh and assessment is independent", async ({ page: p }) => {
  await p.goto("/settings");
  await p.getByLabel("主题").selectOption("dark");
  await p.getByLabel("默认练习难度").selectOption("25");
  await p.getByRole("checkbox").uncheck();
  await button(p, "试听 A4").click();
  await expect(button(p, "停止试听")).toBeVisible();
  await p.reload();
  await expect(p.locator("html")).toHaveAttribute("data-theme", "dark");
  await expect(p.getByRole("checkbox")).not.toBeChecked();
  await p.getByText("音高辨别").click();
  await expect(button(p, "25 音分")).toHaveAttribute("aria-pressed", "true");
  await button(p, "测评模式").click();
  await expect(button(p, "1200 音分")).toHaveAttribute("aria-pressed", "true");
});
test("explorer unlocks a single context by gesture and schedules the selected pitch", async ({
  page: p,
}) => {
  await p.addInitScript(() => {
    const log: number[] = [];
    Object.assign(window, { log });
    const Base = window.AudioContext;
    window.AudioContext = class extends Base {
      constructor() {
        super();
        log.push(0);
      }
      override createOscillator() {
        const o = super.createOscillator();
        const schedule = o.frequency.setValueAtTime.bind(o.frequency);
        o.frequency.setValueAtTime = (f, t) => {
          log.push(f);
          return schedule(f, t);
        };
        return o;
      }
    };
  });
  const log = () => p.evaluate(() => (window as unknown as Window & { log: number[] }).log);
  await p.goto("/explorer");
  await expect(p.getByText(/C4 Do · 261.63/)).toBeVisible();
  expect(await log()).toEqual([]);
  await p.getByRole("button", { name: /^A4/ }).click();
  await expect(p.getByText(/A4 La · 440/)).toBeVisible();
  await expect.poll(log).toEqual([0, 440]);
  await button(p, "升高八度").click();
  await p.keyboard.press("h");
  await expect(p.getByText(/A5 La · 880/)).toBeVisible();
  await expect.poll(log).toEqual([0, 440, 880]);
  await expect(button(p, "停止")).toBeDisabled();
});
test("mobile direct navigation and refresh", async ({ page: p }) => {
  await p.setViewportSize({ width: 375, height: 812 });
  for (const [route, title] of [
    ["", "训练概览"],
    ["direction", "音高辨别"],
    ["explorer", "音符探索"],
    ["history", "训练记录"],
    ["settings", "设置"],
  ]) {
    await p.goto(`/${route}`);
    await p.reload();
    await expect(p.locator("h1")).toHaveText(title);
    expect(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  }
});
test("audio failure invalidates the trial without awarding a response", async ({ page: p }) => {
  await p.addInitScript(() => Object.defineProperty(window, "AudioContext", { value: undefined }));
  await p.goto("/direction");
  await button(p, "开始练习").click();
  await expect(p.getByRole("alert")).toContainText("无法播放");
  await p.getByText("查看训练记录").click();
  const [s] = await backup(p);
  expect(s.trials[0].reason).toBe("audio");
  expect(s.summary.accuracy).toBeNull();
});
test("blocked storage is reported without volatile fallback", async ({ page: p }) => {
  await p.addInitScript(() =>
    Object.defineProperty(window, "indexedDB", {
      get() {
        throw new DOMException("blocked", "SecurityError");
      },
    }),
  );
  await p.goto("/");
  await expect(p.getByText(/本机数据库读写失败/)).toBeVisible();
  await expect(p.locator("nav")).toHaveCount(0);
});
test("changing volume stops measurement and stores the reason", async ({ page: p }) => {
  await p.goto("/direction");
  await button(p, "开始练习").click();
  await button(p, "音量").click();
  await p.getByRole("slider").press("ArrowRight");
  await button(p, "完成").click();
  await expect(p.getByText("练习已中止")).toBeVisible();
  await p.getByText("查看训练记录").click();
  const [s] = await backup(p);
  expect(s.volume).toBe(35);
  expect(s.volumeChange?.to).toBe(36);
});
test("quota rejection surfaces a warning and does not fabricate history", async ({ page: p }) => {
  await p.addInitScript(() => {
    IDBObjectStore.prototype.put = () => {
      throw new DOMException("full", "QuotaExceededError");
    };
  });
  await p.goto("/direction");
  await button(p, "开始练习").click();
  await expect(p.getByRole("alert")).toContainText("空间不足");
  await p.getByText("训练记录", { exact: true }).click();
  await expect(p.getByText("暂无训练记录")).toBeVisible();
});
