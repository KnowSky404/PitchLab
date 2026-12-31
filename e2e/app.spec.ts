import { openTrain } from "./navigation";
import { expect, test, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";
import type { Session } from "../src/domain/training/session";

const button = (p: Page, name: string) => p.getByRole("button", { name, exact: true });
async function backup(p: Page) {
  const download = p.waitForEvent("download");
  await button(p, "导出 JSON").click();
  const data = JSON.parse(await readFile(await (await download).path(), "utf8"));
  expect(data.exportVersion).toBe(1);
  expect(data.appVersion).toBe("0.5.0-beta.2");
  return data.sessions as Session[];
}
test("standard assessment conceals answers and scores all twenty once", async ({ page: p }) => {
  await p.goto("/");
  await expect(p.getByText("暂无训练记录")).toBeVisible();
  await p.getByText("模式与难度").click();
  await button(p, "测评模式").click();
  await button(p, "开始测评").click();
  for (let i = 1; i <= 20; i++) {
    if (i > 1) await button(p, "播放下一题").click();
    await expect(p.getByText(`第 ${i} / 20 题`)).toBeVisible();
    const higher = button(p, "更高");
    await expect(higher).toBeDisabled();
    await expect(higher).toBeEnabled();
    await expect(p.locator("main")).not.toContainText(/Hz|正确|错误|重播|[+-]1200|答对|频率/);
    await expect(p.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
    await higher.click();
  }
  await expect(p.getByText("测评已完成")).toBeVisible();
  await expect(p.getByText("答对 10 / 20")).toBeVisible();
  await expect(p.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
  await button(p, "本组详情").click();
  await expect(p.locator("#round-review tbody tr")).toHaveCount(20);
  await p.getByText("查看训练记录").click();
  await p.reload();
  await expect(p.locator("summary")).toContainText("50%");
  await p.locator("summary").click();
  await expect(p.locator("tbody tr")).toHaveCount(20);
  await expect(p.locator(".summary")).toContainText("答对 10 / 20");
  const [saved] = await backup(p);
  expect(saved.appVersion).toBe("0.5.0-beta.2");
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
  await expect(p.getByText("没有符合当前筛选的训练记录。")).toBeVisible();
  await expect(button(p, "所选 JSON")).toBeDisabled();
  await button(p, "重置筛选").click();
  await p.getByLabel("起始日期").fill("2027-01-02");
  await p.getByLabel("结束日期").fill("2027-01-01");
  await expect(p.getByText("起始日期不能晚于结束日期。")).toBeVisible();
  await expect(p.getByLabel("起始日期")).toHaveAttribute("aria-invalid", "true");
  await expect(button(p, "所选 JSON")).toBeDisabled();
  await button(p, "重置筛选").click();
  await expect(button(p, "所选 JSON")).toBeEnabled();
  await p.locator("summary").click();
  await expect(p.locator("tbody tr")).toHaveCount(10);
  await expect(p.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
  const [s] = await backup(p);
  expect(JSON.stringify(s)).not.toMatch(/轻轻往[上下]哼|gently hum/);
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
  await expect(p.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
  await button(p, "重新选择").click();
  await button(p, "开始练习").click();
  await p.getByRole("link", { name: "退出到首页" }).click();
  await p.getByRole("link", { name: "记录", exact: true }).first().click();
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
  await p.getByRole("checkbox", { name: "显示固定唱名（Do、Re、Mi）" }).uncheck();
  await button(p, "试听 A4").click();
  await expect(button(p, "停止试听")).toBeVisible();
  await p.reload();
  await expect(p.locator("html")).toHaveAttribute("data-theme", "dark");
  await expect(p.getByRole("checkbox", { name: "显示固定唱名（Do、Re、Mi）" })).not.toBeChecked();
  await openTrain(p);
  await p.getByRole("link", { name: "音高辨别", exact: true }).click();
  await expect(button(p, "25 音分")).toHaveAttribute("aria-pressed", "true");
  await button(p, "100 音分").click();
  await button(p, "练习模式").click();
  await expect(button(p, "100 音分")).toHaveAttribute("aria-pressed", "true");
  await button(p, "测评模式").click();
  await expect(button(p, "1200 音分")).toHaveAttribute("aria-pressed", "true");
  await button(p, "200 音分").click();
  await button(p, "测评模式").click();
  await expect(button(p, "200 音分")).toHaveAttribute("aria-pressed", "true");
  await button(p, "练习模式").click();
  await expect(button(p, "25 音分")).toHaveAttribute("aria-pressed", "true");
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
  await p.locator(".keyboard button").first().focus();
  await p.keyboard.press("h");
  await expect(p.getByText(/A5 La · 880/)).toBeVisible();
  await expect.poll(log).toEqual([0, 440, 880]);
  await expect(button(p, "停止")).toBeDisabled();
});
test("mobile direct navigation and refresh", async ({ page: p }) => {
  await p.setViewportSize({ width: 375, height: 812 });
  for (const [route, title] of [
    ["", "今日练习"],
    ["train", "训练目录"],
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
  await expect(p.getByRole("slider")).toHaveAccessibleDescription(/中止正在进行的训练/);
  await p.getByRole("slider").press("ArrowRight");
  await button(p, "完成").click();
  await expect(p.getByText("练习已中止")).toBeVisible();
  await expect(p.getByText(/轻轻往[上下]哼/)).toHaveCount(0);
  await p.getByText("查看训练记录").click();
  const [s] = await backup(p);
  expect(s.volume).toBe(35);
  expect(s.volumeChange?.to).toBe(36);
});
for (const width of [320, 375]) {
  for (const assessment of [false, true]) {
    test(`quota rejection keeps answer and Next reachable without fabricating history (${width}, ${assessment ? "assessment" : "practice"})`, async ({
      page: p,
    }) => {
      await p.addInitScript(() => {
        IDBObjectStore.prototype.put = () => {
          throw new DOMException("full", "QuotaExceededError");
        };
      });
      await p.setViewportSize({ width, height: width === 320 ? 568 : 812 });
      await p.goto("/direction");
      const header = p.locator("header");
      await expect(header).toBeVisible();
      const original = await header.boundingBox();
      if (assessment) await button(p, "测评模式").click();
      await button(p, assessment ? "开始测评" : "开始练习").click();
      const warning = p.getByRole("alert");
      const reachable = async (name: string) => {
        const control = button(p, name);
        await expect(control).toBeEnabled();
        await expect(warning).toContainText("空间不足");
        await expect(warning).toBeVisible();
        expect(await header.boundingBox()).toEqual(original);
        expect(
          await control.evaluate((el) => {
            const r = el.getBoundingClientRect();
            return [r.top + 2, r.top + r.height / 2, r.bottom - 2].every((y) =>
              el.contains(document.elementFromPoint(r.left + r.width / 2, y)),
            );
          }),
        ).toBe(true);
        return control;
      };
      await reachable("更低");
      await (await reachable("更高")).click();
      await (await reachable("播放下一题")).click();
      await expect(p.getByText(assessment ? "第 2 / 20 题" : "第 2 / 10 题")).toBeVisible();
      const higher = await reachable("更高");
      const answer = await higher.boundingBox();
      await button(p, "关闭提示").click();
      await expect(warning).toHaveCount(0);
      expect(await higher.boundingBox()).toEqual(answer);
      expect(await header.boundingBox()).toEqual(original);
      await p.getByRole("link", { name: "退出到首页" }).click();
      await p.getByRole("link", { name: "记录", exact: true }).click();
      await expect(p.getByText("暂无训练记录")).toBeVisible();
    });
  }
}
test("English preference persists across routes and mobile widths", async ({ page: p }) => {
  await p.goto("/settings");
  await p.getByLabel(/Language/).selectOption("en");
  await expect(p.locator("html")).toHaveAttribute("lang", "en");
  await p.setViewportSize({ width: 375, height: 800 });
  for (const path of ["/", "/direction", "/history", "/explorer", "/settings"]) {
    await p.goto(path);
    await expect(p.locator("h1")).toBeVisible();
    expect(
      (await p.locator("body").textContent())?.replace("语言 · Language简体中文English", ""),
    ).not.toMatch(/[\u4e00-\u9fff]/);
    expect(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  }
  await p.getByLabel(/Language/).selectOption("zh-CN");
  await expect(p.locator("h1")).toHaveText("设置");
});
for (const gist of [true, false])
  test(gist ? "secret gist round trip" : "WebDAV conditional round trip", async ({ page: p }) => {
    let content = "",
      writes = 0;
    const id = "abcde12345";
    await p.route(
      gist ? "https://api.github.com/gists**" : "https://dav.example.org/pitchlab.json",
      async (route) => {
        const req = route.request(),
          method = req.method();
        const headers = {
          "access-control-allow-origin": "*",
          "access-control-expose-headers": "ETag",
          etag: '"one"',
        };
        if (gist && method === "GET" && new URL(req.url()).pathname === "/gists") {
          expect(req.headers().authorization).toBe("Bearer test-only");
          return route.fulfill({
            headers,
            json: content ? [{ id, public: false, files: { "pitchlab.json": {} } }] : [],
          });
        }
        if (method === "GET" && !content) return route.fulfill({ status: 404, headers });
        if (method !== "GET") {
          expect(req.postData()).not.toContain("test-only");
          if (gist) {
            expect(method).toBe(writes ? "PATCH" : "POST");
            if (!writes) expect(req.postDataJSON().public).toBe(false);
            content = req.postDataJSON().files["pitchlab.json"].content;
          } else {
            expect(req.headers()[writes ? "if-match" : "if-none-match"]).toBe(
              writes ? '"one"' : "*",
            );
            content = req.postData() ?? "";
          }
          writes++;
        }
        await route.fulfill({
          headers,
          contentType: "application/json",
          body: gist
            ? JSON.stringify({ id, public: false, files: { "pitchlab.json": { content } } })
            : content,
        });
      },
    );
    await p.goto("/settings");
    await p.getByLabel("主题").selectOption("dark");
    if (!gist) {
      await p.getByRole("combobox", { name: "服务" }).selectOption("dav");
      await p.getByLabel("WebDAV URL").fill("https://dav.example.org/");
      await p.getByLabel("用户名").fill("sample");
    }
    const field = p.getByLabel(gist ? "GitHub token" : "应用密码");
    p.once("dialog", (d) => d.dismiss());
    await field.fill("test-only");
    await button(p, "上传到远端").click();
    await expect(field).toHaveValue("");
    expect(writes).toBe(0);
    p.on("dialog", (d) => d.accept());
    for (const action of ["上传到远端", "上传到远端", "从远端拉取"]) {
      if (action === "从远端拉取") {
        // An older or hand-edited backup may carry a valid non-preset target.
        const restored = JSON.parse(content);
        restored.settings.target = 95;
        content = JSON.stringify(restored);
        // Start with no form state or stored discovery hints, as on a second device.
        await p.evaluate(() => localStorage.clear());
        await p.reload();
        if (!gist) {
          await p.getByRole("combobox", { name: "服务" }).selectOption("dav");
          await p.getByLabel("WebDAV URL").fill("https://dav.example.org");
          await p.getByLabel("用户名").fill("sample");
        }
        await p.getByLabel("主题").selectOption("light");
      }
      await field.fill("test-only");
      await button(p, action).click();
      await expect(field).toHaveValue("");
      await expect(p.locator("output")).toContainText("同步成功");
    }
    expect(writes).toBe(2);
    await p.reload();
    await expect(p.getByLabel("主题")).toHaveValue("dark");
    await expect(p.getByLabel("练习目标")).toHaveValue("95");
  });

test("duplicate secret Gists require explicit selection", async ({ page: p }) => {
  const ids = ["abcde11111", "abcde22222"] as const;
  const requests: string[] = [];
  await p.route("https://api.github.com/gists**", async (route) => {
    const path = new URL(route.request().url()).pathname;
    requests.push(`${route.request().method()} ${path}`);
    await route.fulfill({
      headers: { "access-control-allow-origin": "*" },
      json:
        path === "/gists"
          ? ids.map((id) => ({ id, public: false, files: { "pitchlab.json": {} } }))
          : {},
    });
  });
  await p.goto("/settings");
  p.on("dialog", (d) => d.accept());
  const token = p.getByLabel("GitHub token");
  await token.fill("test-only");
  await button(p, "上传到远端").click();
  await p.getByLabel("选择备份").selectOption(ids[1]);
  await expect(token).toHaveValue("");
  await token.fill("test-only");
  // Exercise keyboard activation after the native selection popup.
  await button(p, "从远端拉取").press("Enter");
  await expect(token).toHaveValue("");
  expect(requests).toEqual(["GET /gists", `GET /gists/${ids[1]}`]);
});

test("explorer cancels its active tone on pagehide and waits for another gesture", async ({
  page: p,
}) => {
  await p.addInitScript(() => {
    const events: string[] = [];
    Object.assign(window, { explorerEvents: events });
    let pageHidden = false;
    const Base = window.AudioContext;
    window.AudioContext = class extends Base {
      override createOscillator() {
        const oscillator = super.createOscillator();
        events.push("oscillator");
        const stop = oscillator.stop.bind(oscillator);
        oscillator.stop = (when?: number) => {
          if (when === undefined) events.push("immediate stop");
          stop(when);
          if (!pageHidden && when !== undefined) {
            pageHidden = true;
            // Interrupt the real scheduled oscillator before its natural end.
            window.dispatchEvent(new Event("pagehide"));
          }
        };
        return oscillator;
      }
    };
  });
  const events = () =>
    p.evaluate(() => (window as unknown as Window & { explorerEvents: string[] }).explorerEvents);
  await p.goto("/explorer");
  await p.getByRole("button", { name: /^A4/ }).click();
  await expect.poll(events).toEqual(["oscillator", "immediate stop"]);
  await expect(button(p, "停止")).toBeDisabled();
  // A second source can only come from the next explicit action.
  await p.evaluate(() => window.dispatchEvent(new Event("pageshow")));
  expect(await events()).toEqual(["oscillator", "immediate stop"]);
  await p.getByRole("button", { name: /^C4/ }).click();
  await expect
    .poll(async () => (await events()).filter((event) => event === "oscillator").length)
    .toBe(2);
});
