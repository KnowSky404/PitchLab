import { openTrain } from "./navigation";
import { test, expect, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";

async function input(page: Page) {
  await page.addInitScript(() => {
    Object.defineProperty(navigator, "mediaDevices", { value: {} });
    const Original = window.AudioContext;
    let context: AudioContext;
    window.AudioContext = class extends Original {
      constructor() {
        super();
        context = this;
      }
    };
    Object.defineProperty(navigator.mediaDevices, "getUserMedia", {
      value: async () => {
        const dest = context.createMediaStreamDestination();
        const osc = context.createOscillator();
        osc.frequency.value = 220;
        const gain = context.createGain();
        gain.gain.value = 0.25;
        osc.connect(gain).connect(dest);
        osc.start();
        const track = dest.stream.getAudioTracks()[0];
        Object.assign(window, { track, context, inputGain: gain });
        return dest.stream;
      },
    });
  });
}
const start = (p: Page) => p.getByRole("button", { name: "开启麦克风" }).click();
const released = async (p: Page) =>
  expect.poll(() => p.evaluate(() => Reflect.get(window, "track")?.readyState)).toBe("ended");
test("monitor is opt-in, saves only a comfortable anchor and releases input", async ({
  page: p,
}) => {
  await input(p);
  await p.goto("/monitor");
  expect(await p.evaluate(() => "track" in window)).toBe(false);
  await start(p);
  await expect(p.getByText(/A3 · 220/)).toBeVisible();
  await p.getByRole("button", { name: /保存舒适起点/ }).click();
  await expect(p.getByRole("navigation")).toHaveCount(0);
  await p.getByRole("link", { name: "退出到首页" }).click();
  await openTrain(p);
  await p.getByRole("link", { name: "单音匹配" }).first().click();
  await released(p);
  await expect(p.getByLabel("目标来源")).toHaveValue("anchor");
});
test("denial, late grant and cancellation", async ({ page: p }) => {
  await p.goto("/monitor");
  await p.evaluate(() => {
    Object.defineProperty(navigator, "mediaDevices", { value: {} });
    Object.defineProperty(navigator.mediaDevices, "getUserMedia", {
      configurable: true,
      value: async () => {
        throw Error("denied");
      },
    });
  });
  await start(p);
  await expect(p.getByRole("alert")).toBeVisible();
  await p.evaluate(() => {
    Object.defineProperty(navigator.mediaDevices, "getUserMedia", {
      value: () =>
        new Promise((resolve) =>
          Object.assign(window, {
            give: () =>
              resolve({
                getTracks: () => [{ stop: () => Object.assign(window, { ended: true }) }],
              }),
          }),
        ),
    });
  });
  await start(p);
  await expect(p.getByRole("navigation")).toHaveCount(0);
  await p.getByRole("button", { name: "停止", exact: true }).click();
  await expect(p.getByRole("navigation")).toBeVisible();
  await p.evaluate(() => Reflect.get(window, "give")());
  await expect.poll(() => p.evaluate(() => "ended" in window)).toBe(true);
});
test("steady control completes, saves trace, handles suspension and background", async ({
  page: p,
}) => {
  await input(p);
  await p.goto("/control");
  await p.getByLabel("练习动作").selectOption("steady");
  await p.getByRole("checkbox").check();
  await start(p);
  await expect(p.getByRole("heading", { name: /1 · 达标/ })).toBeVisible({ timeout: 12000 });
  await released(p);
  await expect(p.getByText("训练结果已保存")).toBeVisible();
  await start(p);
  await expect(p.getByText(/A3 · 220/)).toBeVisible();
  await p.evaluate(() => Reflect.get(window, "context").suspend());
  await released(p);
  await expect(p.getByRole("alert")).toBeVisible();
  await start(p);
  await expect(p.getByText(/A3 · 220/)).toBeVisible();
  await p.evaluate(() => {
    Object.defineProperty(document, "hidden", { value: true });
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await released(p);
});
for (const feedback of ["guided", "delayed", "unassisted"])
  test(`matching reference and feedback ${feedback}`, async ({ page: p }) => {
    await input(p);
    await p.setViewportSize({ width: 375, height: 800 });
    await p.goto("/matching");
    await p.getByLabel("目标频率").fill("220");
    await p.getByLabel("反馈方式").selectOption(feedback);
    await start(p);
    for (let i = 1; i <= (feedback === "unassisted" ? 3 : 1); i++) {
      await expect(p.getByRole("status")).toContainText("正在播放");
      await expect(p.locator("main svg[role=img]")).toHaveCount(0);
      await expect(p.getByRole("status")).toContainText("请轻哼");
      if (feedback === "guided") {
        await expect(p.getByText(/在目标区间/)).toBeVisible();
        await p.getByRole("button", { name: /重播并/ }).click();
        await expect(p.getByRole("status")).toContainText("正在播放");
      } else {
        if (i > 1) {
          const stored = await p.evaluate(
            () =>
              new Promise<number>((resolve, reject) => {
                const request = indexedDB.open("pitchlab");
                request.onsuccess = () => {
                  const db = request.result;
                  const rows = db.transaction("sessions").objectStore("sessions").getAll();
                  rows.onsuccess = () => {
                    resolve(rows.result[0].trials.length);
                    db.close();
                  };
                };
                request.onerror = () => reject(request.error);
              }),
          );
          expect(stored).toBe(0);
        }
        await p.waitForTimeout(1000);
        await expect(p.locator("main")).not.toContainText(/Hz|偏低|偏高|达标|音分|重播|置信度/);
        await expect(p.locator("main .trace")).toHaveCount(0);
      }
    }
    await expect(p.getByRole("heading", { name: /1 · 达标/ })).toBeVisible({ timeout: 12000 });
    await released(p);
    expect(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
    await p.goto("/history");
    const pending = p.waitForEvent("download");
    await p.getByRole("button", { name: "导出 JSON", exact: true }).click();
    const json = JSON.parse(await readFile(await (await pending).path(), "utf8"));
    expect(json.exportVersion).toBe(2);
    expect(json.appVersion).toBe("0.5.0-beta.2");
    expect(json.sessions[0].appVersion).toBe("0.5.0-beta.2");
    await p.getByLabel("模块").selectOption("control");
    await expect(p.getByText("没有符合当前筛选的训练记录。")).toBeVisible();
    await p.getByLabel("模块").selectOption("matching");
    await p.getByLabel("反馈", { exact: true }).selectOption(feedback);
    await expect(p.locator("summary")).toHaveCount(1);
    const csv = p.waitForEvent("download");
    await p.getByRole("button", { name: "逐题 CSV" }).click();
    expect(await readFile(await (await csv).path(), "utf8")).toContain("initialCents");
    expect(json.sessions[0].trials).toHaveLength(feedback === "unassisted" ? 3 : 1);
    expect(json.sessions[0].trials[0].trace).toBeNull();
    expect(json.sessions[0].trials[0].metrics.initialCents).toBeCloseTo(0, 0);
    expect(json.sessions[0].trials[0].replays).toBe(Number(feedback === "guided"));
  });

test("disconnected microphone closes capture and navigation stays localized", async ({
  page: p,
}) => {
  await input(p);
  await p.goto("/monitor");
  await start(p);
  await expect(p.getByRole("heading", { name: /A3/ })).toBeVisible();
  await p.evaluate(() => Reflect.get(window, "track").dispatchEvent(new Event("ended")));
  await released(p);
  await expect(p.getByRole("alert")).toBeVisible();
  await p.evaluate(() => localStorage.setItem("pitchlab.language", "en"));
  for (const path of ["monitor", "control", "matching"]) {
    await p.setViewportSize({ width: 375, height: 740 });
    await p.goto(`/${path}`);
    await expect(p.getByRole("button", { name: "Start microphone" })).toBeVisible();
    await expect(p.locator("body")).not.toContainText(/[一-龥]/);
    expect(await p.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
  }
});

test("a voice heard only during reference playback cannot earn a match", async ({ page: p }) => {
  await input(p);
  await p.goto("/matching");
  await p.getByLabel("目标频率").fill("220");
  await p.getByRole("checkbox").check();
  await start(p);
  await expect(p.getByRole("status")).toContainText("正在播放");
  await p.evaluate(() => {
    Reflect.get(window, "inputGain").gain.value = 0;
  });
  await expect(p.getByRole("heading", { name: /1 · 数据不足/ })).toBeVisible({ timeout: 12000 });
  await released(p);
  await p.goto("/history");
  const pending = p.waitForEvent("download");
  await p.getByRole("button", { name: "所选 JSON" }).click();
  const json = JSON.parse(await readFile(await (await pending).path(), "utf8"));
  const trial = json.sessions[0].trials[0];
  expect(trial.metrics.validMs).toBe(0);
  expect(trial.metrics.maeCents).toBeNull();
  expect(trial.trace[0]).toEqual([64, null]);
  expect(trial.trace.length).toBeLessThanOrEqual(125);
});
