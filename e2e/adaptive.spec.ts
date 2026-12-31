import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { test, expect, type Page } from "@playwright/test";

const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const start = (page: Page) => page.getByRole("button", { name: /Start and play/ });
const samples = (page: Page) =>
  page.evaluate(() => {
    const { tones, peaks, stores } = window as unknown as {
      tones: number[];
      peaks: number[];
      stores: string[];
    };
    return { tones, peaks, stores };
  });

test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    if (!localStorage.getItem("pitchlab.language")) localStorage.setItem("pitchlab.language", "en");
    const tones: number[] = [],
      peaks: number[] = [],
      stores: string[] = [];
    Object.assign(window, { tones, peaks, stores });
    const open = indexedDB.open.bind(indexedDB);
    indexedDB.open = (name, version) => {
      stores.push(name);
      return open(name, version);
    };
    window.AudioContext = class extends AudioContext {
      constructor() {
        super();
        Object.assign(window, { suspendAudio: () => this.suspend() });
      }
      override createGain() {
        const g = super.createGain(),
          param = g.gain;
        const set = param.setValueAtTime.bind(param),
          ramp = param.linearRampToValueAtTime.bind(param);
        param.value = 0;
        param.setValueAtTime = (_, t) => set(0, t);
        param.linearRampToValueAtTime = (v, t) => {
          if (v > 0) peaks.push(v);
          return ramp(0, t);
        };
        return g;
      }
      override createOscillator() {
        const o = super.createOscillator();
        const set = o.frequency.setValueAtTime.bind(o.frequency);
        o.frequency.setValueAtTime = (v, t) => {
          tones.push(v);
          return set(v, t);
        };
        return o;
      }
    };
  });
});

async function respond(page: Page, i: number, hit: boolean) {
  const main = page.locator("main");
  await expect(button(page, "Higher")).toBeEnabled();
  expect(await main.ariaSnapshot()).not.toMatch(
    /Correct|Incorrect|Hz|cents|suggested|Replay|Wilson|Save/i,
  );
  const { tones, peaks } = await samples(page);
  expect(tones.length).toBe(2 * i);
  expect(peaks).toHaveLength(tones.length);
  expect(new Set(peaks).size).toBe(1);
  const higher = tones[2 * i - 1] > tones[2 * i - 2];
  await button(page, higher === hit ? "Higher" : "Lower").click();
  await expect(
    main.getByRole("heading", { name: hit ? "Correct" : "Incorrect", exact: true }),
  ).toBeVisible();
  return Math.round(Math.abs(1200 * Math.log2(tones[2 * i - 1] / tones[2 * i - 2])));
}

test("explicit gestures, concealed answer and a rule-based next step only at sixteen", async ({
  page,
}) => {
  await page.goto("/");
  await openTrain(page);
  await page.getByRole("link", { name: "Adaptive pitch practice" }).click();
  await expect(start(page)).toBeEnabled();
  expect((await samples(page)).tones).toHaveLength(0);
  await start(page).press("Enter");
  await expect(button(page, "Higher")).toBeDisabled();
  const main = page.locator("main");
  for (let i = 1; i <= 16; i++) {
    if (i > 1) await button(page, "Play next").click();
    const d = await respond(page, i, i % 3 !== 0);
    expect(d).toBe(i % 3 === 0 ? 50 : 100);
    if (i < 16) await expect(main).not.toContainText("suggested by the rule");
  }
  await expect(main).toContainText("Next gap suggested by the rule · 100 cents");
  await expect(main).not.toContainText(/Wilson|Save block|accuracy/i);
  expect((await samples(page)).stores).not.toContain("pitchlab-exercises");
  await page.evaluate(() => {
    window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true }));
    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
  });
  await expect(start(page)).toBeVisible();
  await expect(main).not.toContainText("suggested by the rule");
  await page.goto("/history");
  await expect(page.locator("main")).not.toContainText("Adaptive pitch practice");
});

test("three blocked movements stop without suggestion and allow an explicit fresh run", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 720 });
  await page.emulateMedia({ colorScheme: "dark" });
  await page.goto("/adaptive");
  await start(page).click();
  for (let i = 1; i <= 5; i++) {
    if (i > 1) await button(page, "Play next").click();
    expect(await respond(page, i, false)).toBe(Math.min(400, 100 * 2 ** (i - 1)));
  }
  await expect(page.locator("main")).toContainText("Three changes were blocked");
  await expect(page.locator("main")).not.toContainText(/suggested by the rule|Wilson|Next gap/i);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "Volume").click();
  await page.getByRole("slider").press("ArrowRight");
  await button(page, "Volume").click();
  await expect(page.locator("main")).not.toContainText("Practice stopped");
  await expect(start(page)).toBeVisible();
  expect((await samples(page)).tones).toHaveLength(10);
});

test("interruptions revoke playing, answer and feedback states without a result", async ({
  page,
}) => {
  await page.goto("/adaptive");
  for (const cause of ["stop", "hide", "volume", "suspend", "navigation"]) {
    await start(page).click();
    if (cause === "stop") await button(page, "Stop practice").click();
    else {
      await expect(button(page, "Higher")).toBeEnabled();
      if (cause === "hide") {
        await button(page, "Higher").click();
        await page.evaluate(() => {
          Object.defineProperty(document, "hidden", { value: true, configurable: true });
          document.dispatchEvent(new Event("visibilitychange"));
          Reflect.deleteProperty(document, "hidden");
        });
      } else if (cause === "volume") {
        await button(page, "Volume").click();
        await page.getByRole("slider").press("ArrowRight");
        await button(page, "Volume").click();
      } else if (cause === "suspend")
        await page.evaluate(() =>
          (window as unknown as { suspendAudio: () => Promise<void> }).suspendAudio(),
        );
      else {
        await page.getByRole("link", { name: "Exit to Home", exact: true }).click();
        await openTrain(page);
        await page.getByRole("link", { name: "Adaptive pitch practice" }).click();
      }
    }
    await expect(start(page)).toBeVisible();
    await expect(page.locator("main")).not.toContainText(
      /Next gap|Wilson|Practice finished|Incorrect/i,
    );
  }
});

test("timeout and stale resume cannot start a tone", async ({ page }) => {
  await page.addInitScript(() => {
    window.AudioContext = class extends AudioContext {
      override get state(): AudioContextState {
        return "suspended";
      }
      override resume() {
        return new Promise<void>((resolve) => {
          Object.assign(window, {
            release: () => {
              Object.defineProperty(this, "state", { value: "running" });
              resolve();
            },
          });
        });
      }
    };
  });
  await page.goto("/adaptive");
  await start(page).click();
  await expect(page.locator("main")).toContainText("Practice could not continue");
  await page.evaluate(() => (window as unknown as { release: () => void }).release());
  expect((await samples(page)).tones).toHaveLength(0);
  await expect(start(page)).toBeVisible();
});

test("Chinese keyboard flow retains visible focus and fits a small screen", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 700 });
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.goto("/adaptive");
  await expect(page.getByRole("heading", { name: "自适应音高练习" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await page.getByRole("button", { name: /开始并播放/ }).press("Enter");
  const higher = button(page, "更高");
  await expect(higher).toBeEnabled();
  await page.locator("main").getByRole("status").focus();
  await traverse(page);
  await expect(higher).toBeFocused();
  expect(await higher.evaluate((el) => getComputedStyle(el).outlineStyle)).not.toBe("none");
  await page.keyboard.press("Enter");
  await expect(button(page, "播放下一题")).toBeVisible();
  await button(page, "停止练习").click();
  await expect(page.locator("main")).toContainText("未生成结果");
});
