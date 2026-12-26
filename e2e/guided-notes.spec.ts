import { quickBack } from "./quickBack";
import { test, expect, type Page } from "@playwright/test";
const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const start = (page: Page) => page.getByRole("button", { name: /Start and play/ });
type Capture = {
  tones: number[];
  onsets: number[];
  peaks: number[];
  writes: string[];
  mic: number;
};
const capture = (page: Page) =>
  page.evaluate(() => (window as unknown as { capture: Capture }).capture);
const hz = (midi: number) => 440 * 2 ** ((midi - 69) / 12);
const forbidden = /Target|You chose|Correct|Incorrect|results|Mistaken|Hz|Save|Review answers/i;
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => {
    if (!localStorage.getItem("pitchlab.language")) localStorage.setItem("pitchlab.language", "en");
    const record: Capture = { tones: [], onsets: [], peaks: [], writes: [], mic: 0 };
    Object.assign(window, { capture: record });
    const transaction = IDBDatabase.prototype.transaction;
    IDBDatabase.prototype.transaction = function (...args) {
      if (args[1] === "readwrite") record.writes.push(this.name);
      return transaction.apply(this, args);
    };
    if (navigator.mediaDevices)
      navigator.mediaDevices.getUserMedia = async () => {
        record.mic++;
        throw Error("No microphone");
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
          if (v > 0) record.peaks.push(v);
          return ramp(0, t);
        };
        return g;
      }
      override createOscillator() {
        const o = super.createOscillator();
        const set = o.frequency.setValueAtTime.bind(o.frequency);
        o.frequency.setValueAtTime = (v, t) => {
          record.tones.push(v);
          record.onsets.push(t);
          return set(v, t);
        };
        return o;
      }
    };
  });
});
test("preview each named option without a trial or write", async ({ page }) => {
  await page.goto("/");
  await page.getByRole("link", { name: "Guided note identification" }).click();
  await expect(page).toHaveTitle(/Guided note identification/);
  await expect(start(page)).toBeEnabled();
  const before = await capture(page);
  expect(before.tones).toEqual([]);
  for (const n of ["C4", "E4", "G4", "D4", "F4", "A4"]) {
    if (n === "D4") await button(page, "D4 / F4 / A4").click();
    await button(page, n).press("Enter");
    await expect(start(page)).toBeEnabled();
    await expect(button(page, n)).toBeFocused();
  }
  const data = await capture(page);
  expect(data.tones).toHaveLength(6);
  [60, 64, 67, 62, 65, 69].forEach((midi, i) => {
    expect(data.tones[i]).toBeCloseTo(hz(midi), 9);
  });
  expect(data.writes).toEqual(before.writes);
  expect(data.mic).toBe(0);
  await expect(page.locator("main")).toContainText("33⅓%");
});

test("practice gives exact replay, concealed answers and complete feedback for both notes", async ({
  page,
}) => {
  await page.goto("/notes");
  await expect(start(page)).toBeEnabled();
  const before = await capture(page);
  await start(page).press("Enter");
  const first = button(page, "E4");
  const main = page.locator("main");
  await expect(first).toBeDisabled();
  for (let i = 0; i < 8; i++) {
    if (i) await button(page, "Play next").click();
    await expect(first).toBeEnabled();
    expect(await main.ariaSnapshot()).not.toMatch(forbidden);
    if (!i) {
      await page.keyboard.press("Tab");
      await expect(first).toBeFocused();
      for (let j = 0; j < 2; j++) {
        await button(page, `Replay · ${j}/2`).click();
        await expect(first).toBeEnabled();
      }
      await expect(button(page, "Replay · 2/2")).toBeDisabled();
      const { tones, onsets } = await capture(page);
      expect(tones).toEqual(Array(3).fill(tones.slice(0, 2)).flat());
      for (let k = 0; k < 6; k += 2) expect(onsets[k + 1] - onsets[k]).toBeCloseTo(0.6, 8);
    }
    const { tones } = await capture(page);
    expect(tones).toHaveLength(2 * (i + 3));
    expect(tones.at(-2)).toBeCloseTo(hz(60), 9);
    const target = Math.abs(tones[tones.length - 1] - hz(64)) < 1e-9 ? "E4" : "G4";
    await first.click();
    await expect(main.getByRole("status")).toContainText(`Target ${target} · You chose E4`);
  }
  await expect(main).toContainText("Correct answers · 4 / 8");
  await expect(main).toContainText("Mistaken choices · E4 × 4");
  await expect(main).toContainText("50%");
  const after = await capture(page);
  expect(new Set(after.peaks).size).toBe(1);
  expect(after.peaks).toHaveLength(20);
  expect(after.mic).toBe(0);
  expect(after.writes).toEqual(before.writes);
  await page.evaluate(() =>
    window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true })),
  );
  await expect(start(page)).toBeEnabled();
  await expect(main).not.toContainText("Correct answers");
});

test("three-note assessment has neutral transitions, one listen and only final results", async ({
  page,
}) => {
  test.setTimeout(120000);
  await page.goto("/notes");
  const main = page.locator("main");
  await button(page, "D4 / F4 / A4").click();
  await button(page, "Assessment").click();
  await expect(main).toContainText("Questions · 24");
  const before = await capture(page);
  await start(page).click();
  const first = button(page, "D4");
  const variants = new Set<string>();
  for (let i = 0; i < 24; i++) {
    if (i) await button(page, "Play next").click();
    await expect(first).toBeEnabled();
    const view = await main.ariaSnapshot();
    expect(view).not.toMatch(forbidden);
    expect(view).not.toMatch(/Replay|Preview/);
    variants.add(view.replace(/\d+ \/ 24/, "n / 24"));
    await first.evaluate((el) => {
      (el as HTMLElement).click();
      (el as HTMLElement).click();
    });
    if (i !== 23) {
      await expect(button(page, "Play next")).toBeEnabled();
      expect(await main.ariaSnapshot()).not.toMatch(forbidden);
    }
  }
  expect(variants.size).toBe(1);
  await expect(main).toContainText("Correct answers · 8 / 24");
  await expect(main).toContainText("33⅓%");
  await expect(main.getByText("Mistaken choices · D4 × 8", { exact: true })).toHaveCount(2);
  const after = await capture(page);
  expect(after.writes).toEqual(before.writes);
  expect(after.tones).toHaveLength(48);
  for (let i = 0; i < 48; i += 2) expect(after.tones[i]).toBeCloseTo(hz(60), 9);
  for (const midi of [62, 65, 69])
    expect(after.tones.filter((x) => Math.abs(x - hz(midi)) < 1e-9)).toHaveLength(8);
  await main.locator("summary").click();
  await expect(main.locator("li")).toHaveCount(24);
});

test("stop, background, volume, suspended output and route exit discard incomplete work", async ({
  page,
}) => {
  await page.goto("/notes");
  const main = page.locator("main");
  for (const cause of ["stop", "hidden", "volume", "suspend", "route"]) {
    await start(page).click();
    if (cause === "stop") await button(page, "Stop block").click();
    if (cause === "hidden") {
      await button(page, "E4").click();
      await page.evaluate(() => {
        Object.defineProperty(document, "hidden", { value: true, configurable: true });
        document.dispatchEvent(new Event("visibilitychange"));
        Reflect.deleteProperty(document, "hidden");
      });
    }
    if (cause === "volume") {
      await expect(button(page, "E4")).toBeEnabled();
      await button(page, "Volume").click();
      await page.getByRole("slider").press("ArrowRight");
      await button(page, "Volume").click();
    }
    if (cause === "suspend") {
      await expect(button(page, "E4")).toBeEnabled();
      await page.evaluate(() =>
        (window as unknown as { suspendAudio: () => Promise<void> }).suspendAudio(),
      );
    }
    if (cause === "route") {
      await page.getByRole("link", { name: "Overview", exact: true }).click();
      await page.getByRole("link", { name: "Guided note identification" }).click();
    } else await expect(main).toContainText(`Unanswered · ${cause === "hidden" ? 7 : 8}`);
    await expect(start(page)).toBeVisible();
    await expect(main).not.toContainText(/Correct answers|You chose|Review answers/);
  }
});

test("cancelled preview and timed-out unlock ignore late completion", async ({ page }) => {
  await page.addInitScript(() => {
    const releases: (() => void)[] = [];
    Object.assign(window, { releases });
    window.AudioContext = class extends AudioContext {
      override get state(): AudioContextState {
        return "suspended";
      }
      override resume() {
        return new Promise<void>((resolve) =>
          releases.push(() => {
            Object.defineProperty(this, "state", { value: "running" });
            resolve();
          }),
        );
      }
    };
  });
  await page.goto("/notes");
  await button(page, "C4").click();
  await button(page, "Cancel audio").click();
  await start(page).click();
  await expect(page.locator("main")).toContainText("Could not finish");
  await page.evaluate(() =>
    (window as unknown as { releases: (() => void)[] }).releases.forEach((f) => {
      f();
    }),
  );
  await expect(start(page)).toBeEnabled();
  expect((await capture(page)).tones).toHaveLength(0);
});

test("Chinese keyboard practice on a narrow screen", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 700 });
  await page.emulateMedia({ colorScheme: "dark" });
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.goto("/notes");
  const begin = page.getByRole("button", { name: /开始并播放/ });
  await expect(begin).toBeEnabled();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "D4 / F4 / A4").press("Enter");
  await begin.press("Enter");
  await expect(button(page, "D4")).toBeEnabled();
  await page.keyboard.press("Tab");
  await expect(button(page, "D4")).toBeFocused();
  expect(await button(page, "D4").evaluate((el) => getComputedStyle(el).outlineStyle)).not.toBe(
    "none",
  );
  await page.keyboard.press("Enter");
  await expect(page.locator("main")).toContainText("你的选择 D4");
  await button(page, "停止本组").press("Enter");
  await expect(page.locator("main")).toContainText("未作答题数 · 11");
});

test("immediate Back cancels pending unlock even if the destination had no time to paint", async ({
  page,
}) => {
  await page.addInitScript(() => {
    window.AudioContext = class extends AudioContext {
      override get state(): AudioContextState {
        return "suspended";
      }
      override resume() {
        return new Promise<void>((resolve) =>
          Object.assign(window, {
            release: () => {
              Object.defineProperty(this, "state", { value: "running" });
              resolve();
            },
          }),
        );
      }
    };
  });
  await page.goto("/notes");
  await start(page).click();
  await expect(button(page, "E4")).toBeDisabled();
  await quickBack(page.getByRole("link", { name: "Overview", exact: true }), "/", "/notes");
  await page.evaluate(() => (window as unknown as { release: () => void }).release());
  await expect(start(page)).toBeEnabled();
  expect((await capture(page)).tones).toEqual([]);
  await expect(page.locator("main")).not.toContainText(
    /Choose your answer|Could not finish|You chose/,
  );
});
