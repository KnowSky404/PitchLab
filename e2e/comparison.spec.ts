import { readFile } from "node:fs/promises";
import { openTrain } from "./navigation";
import { expect, test, type Page } from "@playwright/test";

const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
async function setup(page: Page) {
  await page.addInitScript(() => {
    if (location.pathname === "/compare") localStorage.setItem("pitchlab.language", "en");
    const tones: number[] = [];
    const peaks: number[] = [];
    const dbs: string[] = [];
    const open = indexedDB.open.bind(indexedDB);
    indexedDB.open = (name, version) => {
      dbs.push(name);
      return open(name, version);
    };
    Object.assign(window, { tones, peaks, dbs });
    window.AudioContext = class extends AudioContext {
      constructor() {
        super();
        Object.assign(window, { suspendAudio: () => this.suspend() });
      }
      override createGain() {
        const g = super.createGain(),
          param = g.gain;
        param.value = 0;
        const set = param.setValueAtTime.bind(param);
        const ramp = param.linearRampToValueAtTime.bind(param);
        param.setValueAtTime = (_, t) => set(0, t);
        param.linearRampToValueAtTime = (x, t) => {
          if (x > 0) peaks.push(x);
          return ramp(0, t);
        };
        return g;
      }
      override createOscillator() {
        const osc = super.createOscillator();
        const set = osc.frequency.setValueAtTime.bind(osc.frequency);
        osc.frequency.setValueAtTime = (x, t) => {
          tones.push(x);
          return set(x, t);
        };
        return osc;
      }
    };
  });
  await page.goto("/compare");
}
const begin = (page: Page) => page.getByRole("button", { name: /Start and play/ });
const snapshot = (page: Page) =>
  page.evaluate(() => {
    const { tones, peaks, dbs } = window as unknown as {
      tones: number[];
      peaks: number[];
      dbs: string[];
    };
    return { tones, peaks, dbs };
  });

for (const task of ["pitch", "gain"]) {
  for (const practice of [true, false]) {
    test(`${task} ${practice ? "practice" : "assessment"} is complete-only and replay-safe`, async ({
      page,
    }) => {
      await setup(page);
      await page.getByRole("combobox", { name: "Exercise" }).selectOption(task);
      if (!practice)
        await page.getByRole("combobox", { name: "Session mode" }).selectOption("assessment");
      await begin(page).press("Enter");
      const choice = button(page, task === "gain" ? "First" : "Higher");
      const replay = page.getByRole("button", { name: /Replay/ });
      const main = page.locator("main");
      const n = practice ? 12 : 24;
      for (let i = 0; i < n; i++) {
        if (i) await button(page, "Play next").click();
        if (!i) await expect(choice).toBeDisabled();
        await expect(choice).toBeEnabled();
        if (practice && !i) {
          const a = await snapshot(page);
          await replay.click();
          await expect(choice).toBeEnabled();
          const b = await snapshot(page);
          expect(b.tones).toEqual([...a.tones, ...a.tones]);
          expect(b.peaks).toEqual([...a.peaks, ...a.peaks]);
        }
        if (!practice) await expect(replay).toHaveCount(0);
        expect(await main.ariaSnapshot()).not.toMatch(
          /Correct|Incorrect|choice|Wilson|Hz|0\.08|0\.16|Rising gain|Falling gain/i,
        );
        await choice.click();
        if (i + 1 < n) {
          await expect(button(page, "Play next")).toBeVisible();
          if (practice) await expect(main).toContainText("Correct choice");
          else
            expect(await main.ariaSnapshot()).not.toMatch(
              /Correct|Incorrect|Wilson|Hz|0\.08|0\.16/i,
            );
        }
      }
      if (practice) {
        await expect(main.getByRole("status")).toContainText("12 ·");
        await expect(main.getByRole("status").getByText(/Correct choice/)).toBeVisible();
      }
      await expect(main).toContainText("95% Wilson");
      await expect(main).toContainText(`${n / 2}/${n} · 50.0%`);
      const { tones, peaks, dbs } = await snapshot(page);
      expect(dbs).not.toContain("pitchlab-exercises");
      expect(tones).toHaveLength(2 * (n + Number(practice)));
      expect(peaks).toHaveLength(tones.length);
      expect(tones.every((x) => x === 440)).toBe(task === "gain");
      await page.getByText("Review pairs").click();
      await expect(main.getByRole("listitem")).toHaveCount(n);
      const permission = page.getByRole("checkbox", { name: /Allow access/ });
      const preview = button(page, "Preview local save");
      const confirm = button(page, "Confirm save");
      await expect(preview).toBeDisabled();
      await permission.check();
      await preview.click();
      await expect(confirm).toBeVisible();
      await expect(page.getByRole("button", { name: /Repeat block/ })).toBeDisabled();
      const detail = await main.getByText(/Local total 0 → 1/).innerText();
      await button(page, "Cancel this action").click();
      await expect(confirm).toHaveCount(0);
      await preview.click();
      if (practice) {
        await page.evaluate(() => {
          const add = IDBObjectStore.prototype.add;
          IDBObjectStore.prototype.add = () => {
            IDBObjectStore.prototype.add = add;
            throw new DOMException("synthetic", "QuotaExceededError");
          };
        });
        await confirm.click();
        await expect(page.getByRole("alert")).toContainText("Could not verify");
        await expect(main).toContainText("95% Wilson");
        await expect(permission).not.toBeChecked();
        await permission.check();
        await preview.click();
      }
      await expect(main.getByText(/Local total 0 → 1/)).toHaveText(detail);
      await confirm.click();
      await expect(main).toContainText("This block was saved locally.");
      await page.evaluate(() => {
        const peer = new BroadcastChannel("pitchlab-exercises");
        peer.postMessage("changed");
        peer.close();
      });
      await expect(page.getByRole("alert")).toContainText("Local records changed");
      await permission.check();
      await preview.click();
      await expect(main).toContainText("An identical record was already present");
      await expect(confirm).toHaveCount(0);
      await page.evaluate(() => {
        window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true }));
        window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
      });
      await expect(begin(page)).toBeVisible();
      await expect(main).not.toContainText("Wilson");
      await page.reload();
      await expect(begin(page)).toBeVisible();
      await expect(main).not.toContainText("Wilson");
      await page.getByRole("link", { name: /Pitch and amplitude records/ }).click();
      await expect(permission).not.toBeChecked();
      await permission.check();
      await button(page, "Read local records").click();
      await expect(main.getByRole("article")).toContainText(`${n / 2}/${n} · 50.0%`);
      await expect(main.getByRole("article")).toContainText(practice ? "Practice" : "Assessment");
      const download = page.waitForEvent("download");
      await button(page, "Export all JSON").click();
      const backup = JSON.parse(await readFile(await (await download).path(), "utf8"));
      expect(backup.attempts).toHaveLength(1);
      expect(backup.attempts[0].appVersion).toBe("0.5.0-beta.2");
    });
  }
}

test("interruptions retire the block even between pairs and while awaiting a choice", async ({
  page,
}) => {
  await setup(page);
  for (const cause of ["stop", "volume", "hidden", "pagehide", "suspend", "navigation"]) {
    await begin(page).click();
    if (cause === "stop") await button(page, "Stop block").click();
    else {
      await expect(button(page, "Higher")).toBeEnabled();
      if (cause === "volume") {
        await button(page, "Volume").click();
        await page.getByRole("slider").press("ArrowRight");
        await button(page, "Volume").click();
      } else if (cause === "navigation") {
        await page.getByRole("link", { name: "Exit to Home" }).click();
        await openTrain(page);
        await page.getByRole("link", { name: "Tone Explorer" }).click();
        await page.getByRole("link", { name: "Try pitch and amplitude" }).click();
      } else if (cause === "hidden") {
        await page.evaluate(() => {
          Object.defineProperty(document, "hidden", { value: true, configurable: true });
          document.dispatchEvent(new Event("visibilitychange"));
          Reflect.deleteProperty(document, "hidden");
        });
      } else if (cause === "pagehide") {
        await button(page, "Higher").click();
        await page.evaluate(() => window.dispatchEvent(new Event("pagehide")));
      } else
        await page.evaluate(() =>
          (window as unknown as { suspendAudio: () => Promise<void> }).suspendAudio(),
        );
    }
    await expect(begin(page)).toBeVisible();
    if (cause !== "navigation")
      await expect(page.getByRole("alert")).toContainText(
        `Unanswered · ${cause === "pagehide" ? 11 : 12}`,
      );
    await expect(page.locator("main")).not.toContainText("Wilson");
  }
});

test("labelled examples are separate, silent until requested and fit narrow screens", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 780 });
  await page.emulateMedia({ colorScheme: "dark" });
  await setup(page);
  await expect(begin(page)).toBeVisible();
  expect((await snapshot(page)).tones).toEqual([]);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "Same A4 · second peak larger").click();
  await expect(begin(page)).toBeEnabled();
  await button(page, "Rise 700 cents").click();
  await expect(begin(page)).toBeEnabled();
  await button(page, "Rise 1200 cents").click();
  await expect(begin(page)).toBeEnabled();
  const { tones, peaks } = await snapshot(page);
  expect(tones).toEqual([440, 440, 220, 220 * 2 ** (700 / 1200), 220, 440]);
  expect(peaks[1]).toBe(peaks[0] * 2);
  await page.evaluate(() => localStorage.removeItem("pitchlab.language"));
  await page.goto("/");
  await openTrain(page);
  await page.getByRole("link", { name: "音高与振幅" }).click();
  await expect(page.getByRole("heading", { name: "音高与振幅" })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
});

test("a late unlock after timeout cannot start an assessment", async ({ page }) => {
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
  await setup(page);
  await page.getByRole("combobox", { name: "Session mode" }).selectOption("assessment");
  await begin(page).click();
  await expect(page.getByRole("alert")).toContainText("Unanswered · 24");
  await page.evaluate(() => (window as unknown as { release: () => void }).release());
  expect((await snapshot(page)).tones).toEqual([]);
  await expect(begin(page)).toBeVisible();
  await expect(page.locator("main")).not.toContainText("Wilson");
});

test("comparison repeat confirms discard and requires fresh local permission", async ({ page }) => {
  await setup(page);
  const permission = page.getByRole("checkbox", { name: /Allow access/ });
  const repeat = page.getByRole("button", { name: /Repeat block/ });
  const finish = async () => {
    for (let i = 0; i < 12; i++) {
      if (i) await button(page, "Play next").click();
      await button(page, "Higher").click();
    }
    await expect(page.locator("main")).toContainText("95% Wilson");
    await expect(permission).not.toBeChecked();
  };
  await begin(page).click();
  await finish();
  await permission.check();
  page.once("dialog", (dialog) => dialog.dismiss());
  await repeat.click();
  await expect(permission).toBeChecked();
  expect((await snapshot(page)).tones).toHaveLength(24);
  page.once("dialog", (dialog) => dialog.accept());
  await repeat.click();
  await expect(permission).toHaveCount(0);
  await finish();
  const log = await snapshot(page);
  expect(log.tones).toHaveLength(48);
  expect(log.dbs).not.toContain("pitchlab-exercises");
});
