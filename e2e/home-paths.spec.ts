import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { expect, test, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";
import { quickBack } from "./quickBack";

const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const start = (page: Page) => page.getByRole("link", { name: "Training setup", exact: true });
const status = (page: Page) =>
  page.getByRole("region", { name: "Sound check" }).getByRole("status");

test.beforeEach(async ({ page }) => muteAndObserve(page));

test("all four groups open the existing tools without audio, writes or microphone access", async ({
  page,
}) => {
  await page.goto("/");
  await expect(page.getByText("No sessions yet")).toBeVisible();
  await expect(page.locator("main .primary")).toHaveCount(1);
  await expect(start(page)).toHaveAttribute("href", "/direction");
  await openTrain(page);
  for (const [name, routes] of [
    ["Listening", ["direction", "distance", "notes", "intervals", "compare", "adaptive"]],
    ["Tools", ["explorer", "monitor"]],
    ["Voice", ["control", "matching"]],
    ["Rhythm", ["beat", "patterns"]],
  ] as const) {
    const group = page.getByRole("region", { name, exact: true });
    await expect(group.getByRole("link")).toHaveCount(routes.length);
    for (const route of routes) {
      await group.locator(`a[href="/${route}"]`).click();
      await expect(page).toHaveURL(`/${route}`);
      await expect(page.locator("main h1")).toBeVisible();
      await page.goBack();
      await expect(group).toBeVisible();
      await expect(group.locator(`a[href="/${route}"]`)).toBeFocused();
    }
  }
  expect(await capture(page)).toMatchObject({ mic: 0, tones: [], writes: [] });
});

test("two keyboard activations start practice with the learner’s saved interval and goal intact", async ({
  page,
}) => {
  await page.goto("/settings");
  await page.getByLabel("Default interval").selectOption("25");
  await page.getByLabel("Practice goal").selectOption("90");
  await page.getByRole("link", { name: "Home", exact: true }).click();
  await start(page).press("Enter");
  await expect(button(page, "25 cents")).toHaveAttribute("aria-pressed", "true");
  await expect(button(page, "Practice mode")).toHaveAttribute("aria-pressed", "true");
  expect((await capture(page)).tones).toEqual([]);
  await button(page, "Start Practice").press("Enter");
  await expect(button(page, "Higher")).toBeEnabled();
  expect((await capture(page)).tones).toHaveLength(2);
  await page.getByRole("link", { name: "Exit to Home" }).click();
  await page.getByRole("link", { name: "Settings" }).click();
  await page.reload();
  await expect(page.getByLabel("Practice goal")).toHaveValue("90");
  await expect(page.getByLabel("Default interval")).toHaveValue("25");
});

test("rising and falling examples need gestures, finish in order and stay outside assessment", async ({
  page,
}) => {
  await page.goto("/");
  const up = button(page, "Play rising");
  const down = button(page, "Play falling");
  await expect(up).toHaveAccessibleDescription(/low volume.*unscored and never saved/);
  const before = await page.evaluate(() => JSON.stringify(localStorage));
  expect(await page.evaluate(() => "audioNow" in window)).toBe(false);
  await up.press("Enter");
  await expect(down).toBeDisabled();
  await expect(status(page)).toContainText("second tone is higher");
  await expect(up).toBeFocused();
  await traverse(page);
  await expect(down).toBeFocused();
  await page.keyboard.press("Space");
  await expect(status(page)).toContainText("second tone is lower");
  const log = await capture(page);
  expect(log).toMatchObject({
    tones: [220, 440, 440, 220],
    ended: 4,
    retired: 4,
    writes: [],
    mic: 0,
  });
  expect(log.peaks).toHaveLength(4);
  for (const peak of log.peaks) expect(peak).toBeCloseTo(0.12 * 0.35);
  for (const i of [0, 2]) expect(log.onsets[i + 1] - log.onsets[i]).toBeCloseTo(0.6);
  expect(await page.evaluate(() => JSON.stringify(localStorage))).toBe(before);
  await expect(page.getByText("No sessions yet")).toBeVisible();
  await start(page).click();
  await button(page, "Assessment mode").click();
  await button(page, "Start Assessment").click();
  await expect(button(page, "Higher")).toBeEnabled();
  await expect(page.locator("main")).not.toContainText(
    /rising|falling|Hz|correct|replay|sound check/i,
  );
  await expect(status(page)).toHaveCount(0);
  expect((await capture(page)).tones).toHaveLength(6);
});

test("stop, background and route exit retire each example", async ({ page }) => {
  await page.goto("/");
  const play = button(page, "Play rising");
  await play.press("Space");
  await expect(button(page, "Stop")).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(status(page)).toHaveText("Playback stopped.");
  await expect(play).toBeFocused();
  const first = (await capture(page)).tones.length;
  await play.click();
  await expect.poll(async () => (await capture(page)).tones.length).toBe(first + 2);
  await page.evaluate(() => window.dispatchEvent(new Event("pagehide")));
  await expect(status(page)).toHaveText("Playback stopped.");
  await play.click();
  await expect.poll(async () => (await capture(page)).tones.length).toBe(first + 4);
  await page.evaluate(() => {
    Object.defineProperty(document, "hidden", { configurable: true, value: true });
    document.dispatchEvent(new Event("visibilitychange"));
    Reflect.deleteProperty(document, "hidden");
    document.dispatchEvent(new Event("visibilitychange"));
  });
  await expect(status(page)).toHaveText("Playback stopped.");
  await play.click();
  await expect.poll(async () => (await capture(page)).tones.length).toBe(first + 6);
  await start(page).click();
  await expect(button(page, "Start Practice")).toBeVisible();
  await page.goBack();
  await expect(status(page)).toBeEmpty();
  expect(await capture(page)).toMatchObject({ retired: first + 6, writes: [], mic: 0 });
});

type ExampleWindow = Window & {
  capture: Awaited<ReturnType<typeof capture>>;
  audioNow: () => number;
  example: {
    starts: number[];
    ends: number[];
    disposals: number[];
    inputs: { at: number; ended: number; retired: number; value: number }[];
    stores: string[][];
  };
};

for (const during of [true, false]) {
  test(`volume change ${during ? "stops a playing example" : "preserves a naturally completed example"}`, async ({
    page,
  }) => {
    await page.goto("/");
    await button(page, "Volume").press("Enter");
    const slider = page.getByRole("slider");
    await expect(slider).toHaveValue("35");
    await slider.evaluate((element, during) => {
      const range = element as HTMLInputElement;
      const w = window as unknown as ExampleWindow;
      const log: ExampleWindow["example"] = {
        starts: [],
        ends: [],
        disposals: [],
        inputs: [],
        stores: [],
      };
      w.example = log;
      const transaction = IDBDatabase.prototype.transaction;
      IDBDatabase.prototype.transaction = function (...args) {
        const tx = transaction.apply(this, args);
        if (tx.mode === "readwrite") log.stores.push([...tx.objectStoreNames]);
        return tx;
      };
      range.addEventListener(
        "input",
        () => {
          log.inputs.push({
            at: w.audioNow(),
            ended: w.capture.ended,
            retired: w.capture.retired,
            value: range.valueAsNumber,
          });
        },
        true,
      );

      // Observe real starts and ends. Issue the active input in-page at first onset
      // so opening the popover or a driver round trip cannot consume the example.
      function adjust() {
        if (w.audioNow() < log.starts[0]) {
          requestAnimationFrame(adjust);
          return;
        }
        range.stepDown();
        range.dispatchEvent(new Event("input", { bubbles: true }));
      }
      const create = AudioContext.prototype.createOscillator;
      AudioContext.prototype.createOscillator = function () {
        const osc = create.call(this);
        const start = osc.start.bind(osc);
        osc.start = (when = 0) => {
          start(when);
          log.starts.push(when);
          if (during && log.starts.length === 2) requestAnimationFrame(adjust);
        };
        const stop = osc.stop.bind(osc);
        osc.stop = (when) => {
          stop(when);
          if (when === undefined) log.disposals.push(w.audioNow());
        };
        osc.addEventListener("ended", () => log.ends.push(w.audioNow()));
        return osc;
      };
    }, during);
    await button(page, "Play rising").press("Enter");
    const completed = "Rising means the second tone is higher.";
    if (!during) {
      await expect(status(page)).toHaveText(completed);
      await slider.press("ArrowLeft");
    }
    await expect(slider).toHaveValue("34");
    await expect(slider.locator("..")).toContainText("34%");
    const expected = during ? "Playback stopped." : completed;
    await expect(status(page)).toHaveText(expected);
    // A cancelled second voice must not restart or overwrite the result later.
    await page.waitForFunction(() => {
      const w = window as unknown as ExampleWindow;
      return w.audioNow() > w.capture.stops[1];
    });
    await expect(status(page)).toHaveText(expected);
    const observed = await page.evaluate(() => (window as unknown as ExampleWindow).example);
    const audio = await capture(page);
    console.log(
      "Sound check (audio clock s)",
      page.context().browser()?.browserType().name(),
      JSON.stringify({ ...observed, stops: audio.stops }),
    );
    expect(audio).toMatchObject({ tones: [220, 440], retired: 2, mic: 0, writes: ["pitchlab"] });
    expect(observed.disposals).toHaveLength(2);
    expect(observed.stores).toEqual([["settings"]]);
    expect(observed.starts).toEqual(audio.onsets);
    expect(audio.stops).toHaveLength(2);
    expect(observed.inputs).toHaveLength(1);
    const [input] = observed.inputs;
    expect(input.value).toBe(34);
    if (during) {
      expect(input.at).toBeGreaterThanOrEqual(observed.starts[0]);
      expect(input.at).toBeLessThan(audio.stops[0]);
      expect(input).toMatchObject({ ended: 0, retired: 0 });
      expect(observed.disposals[0]).toBeGreaterThanOrEqual(input.at);
      expect(observed.disposals[1]).toBeLessThan(observed.starts[1]);
    } else {
      expect(observed.ends).toHaveLength(2);
      expect(input.at).toBeGreaterThanOrEqual(audio.stops[1]);
      expect(input.at).toBeGreaterThanOrEqual(observed.ends[1]);
      expect(input).toMatchObject({ ended: 2, retired: 2 });
    }
  });
}

test("immediate Back while unlocking cannot start a late example", async ({ page }) => {
  await page.addInitScript(() => {
    window.AudioContext = class extends AudioContext {
      override get state(): AudioContextState {
        return "suspended";
      }
      override resume() {
        return new Promise<void>((resolve) => {
          window.addEventListener(
            "release",
            () => {
              Object.defineProperty(this, "state", { value: "running" });
              resolve();
            },
            { once: true },
          );
        });
      }
    };
  });
  await page.goto("/");
  await button(page, "Play falling").click();
  await expect(button(page, "Stop")).toBeVisible();
  await quickBack(start(page), "/direction", "/");
  await page.evaluate(() => window.dispatchEvent(new Event("release")));
  await expect(button(page, "Play falling")).toBeEnabled();
  await expect(status(page)).toBeEmpty();
  expect(await capture(page)).toMatchObject({ tones: [], writes: [], mic: 0 });
});

test("audio failure is announced and retry requires a new gesture", async ({ page }) => {
  await page.goto("/");
  await page.evaluate(() => {
    const Base = window.AudioContext;
    window.AudioContext = new Proxy(Base, {
      construct() {
        window.AudioContext = Base;
        throw Error("Output unavailable");
      },
    });
  });
  await button(page, "Play rising").click();
  await expect(status(page)).toContainText("Playback unavailable");
  expect((await capture(page)).tones).toEqual([]);
  await button(page, "Play falling").click();
  await expect(status(page)).toContainText("second tone is lower");
  expect(await capture(page)).toMatchObject({ tones: [440, 220], writes: [], mic: 0 });
});

for (const en of [true, false]) {
  test(`short viewport keyboard navigation in ${en ? "English" : "Chinese"}`, async ({ page }) => {
    const colorScheme = en ? "light" : "dark";
    await page.emulateMedia({ colorScheme });
    if (!en) await page.addInitScript(() => localStorage.setItem("pitchlab.language", "zh-CN"));
    await page.goto("/");
    await expect(page.locator("html")).toHaveAttribute("data-theme", colorScheme);
    for (const width of [320, 160]) {
      await page.setViewportSize({ width, height: 360 });
      await page
        .getByRole("link", { name: en ? "Training setup" : "模式与难度", exact: true })
        .focus();
      for (const group of [".sound-check button", ".catalog a"]) {
        if (group === ".catalog a") {
          await page.locator('nav a[href="/train"]').press("Enter");
          await page.locator("header button").last().focus();
          await expect(page.locator(group)).toHaveCount(12);
        }
        for (const link of await page.locator(group).all()) {
          await traverse(page);
          await expect(link).toBeFocused();
          expect(
            await link.evaluate((el) => {
              const rect = el.getBoundingClientRect();
              const nav = document.querySelector("nav");
              const bottom =
                nav && getComputedStyle(nav).position === "fixed"
                  ? nav.getBoundingClientRect().top
                  : innerHeight;
              return (
                rect.width >= 44 &&
                rect.height >= 44 &&
                rect.top >= 7 &&
                rect.bottom + 7 <= bottom &&
                getComputedStyle(el).outlineStyle !== "none" &&
                document.documentElement.scrollWidth <= innerWidth
              );
            }),
            JSON.stringify([width, await link.innerText(), await link.boundingBox()]),
          ).toBe(true);
        }
      }
      const home = page.locator('nav a[href="/"]');
      await home.press("Enter");
      await expect(page).toHaveURL("/");
      await page.goBack();
      await expect(home).toBeFocused();
      await expect(home).toBeInViewport({ ratio: 1 });
      await home.press("Enter");
    }
  });
}

for (const keyboard of [false, true]) {
  test(`explicit Home play starts one saved-default round and never resumes (keyboard ${keyboard})`, async ({
    page,
  }) => {
    await page.setViewportSize({ width: 320, height: 568 });
    await page.goto("/settings");
    await page.getByLabel("Default interval").selectOption("25");
    await page.getByRole("link", { name: "Home", exact: true }).click();
    const quick = button(page, "Play practice");
    await expect(quick).toHaveAccessibleDescription(
      /10 trials.*25 cents.*35%.*saves locally.*ends the round/,
    );
    expect((await capture(page)).tones).toHaveLength(0);
    expect(
      await quick.evaluate((el) => {
        const r = el.getBoundingClientRect();
        return [r.top + 2, r.bottom - 2].every((y) =>
          el.contains(document.elementFromPoint(r.x + r.width / 2, y)),
        );
      }),
    ).toBe(true);
    if (keyboard) await quick.press("Enter");
    else await quick.dblclick({ delay: 60 });
    await expect(page).toHaveURL("/direction");
    await expect(page.getByRole("navigation")).toHaveCount(0);
    const higher = button(page, "Higher");
    await expect(higher).toBeEnabled();
    await expect(page.locator("main")).toContainText("Practice · 25 cents");
    if (keyboard) {
      await traverse(page);
      await expect(higher).toBeFocused();
    }
    const log = await capture(page);
    expect(log.tones).toHaveLength(2);
    expect(Math.abs(1200 * Math.log2(log.tones[1] / log.tones[0]))).toBeCloseTo(25, 5);
    await page.goBack();
    await expect(quick).toBeFocused();
    await page.goForward();
    await expect(button(page, "Start Practice")).toBeEnabled();
    expect((await capture(page)).tones).toEqual(log.tones);
    await page.reload();
    await expect(button(page, "Start Practice")).toBeEnabled();
    expect(await capture(page)).toMatchObject({ tones: [], mic: 0, writes: [] });
  });
}

test("Home play retires a sound check and stays silent on immediate Back during unlock", async ({
  page,
}) => {
  await page.addInitScript(() => {
    window.AudioContext = class extends AudioContext {
      override get state(): AudioContextState {
        return "suspended";
      }
      override resume() {
        return new Promise<void>((resolve) =>
          window.addEventListener(
            "unlock-test",
            () => {
              Object.defineProperty(this, "state", { value: "running" });
              resolve();
            },
            { once: true },
          ),
        );
      }
    };
  });
  await page.goto("/");
  await button(page, "Play rising").click();
  await expect(button(page, "Stop")).toBeVisible();
  const quick = button(page, "Play practice");
  expect(
    await quick.evaluate(async (el) => {
      const pop = new Promise<string>((r) =>
        window.addEventListener("popstate", () => r(location.pathname), { once: true }),
      );
      (el as HTMLButtonElement).click();
      const path = location.pathname;
      history.back();
      return [path, await pop];
    }),
  ).toEqual(["/direction", "/"]);
  await expect(quick).toBeFocused();
  await page.evaluate(() => window.dispatchEvent(new Event("unlock-test")));
  await page.goForward();
  await expect(button(page, "Start Practice")).toBeEnabled();
  expect(await capture(page)).toMatchObject({ tones: [], mic: 0 });
});

test("Home play reaches the result in 20 actions and opens its review in 21", async ({ page }) => {
  await page.setViewportSize({ width: 320, height: 568 });
  await page.goto("/");
  const click = async (name: string) => button(page, name).click();
  await click("Play practice");
  for (let i = 0; i < 10; i++) {
    if (i) await click("Play next");
    await click("Higher");
  }
  await expect(page.locator(".direction-result")).toContainText("Correct 5 / 10");
  await expect(page.getByText("Results saved", { exact: true })).toBeVisible();
  await click("Review this round");
  await expect(page.locator("#round-review tbody tr")).toHaveCount(10);
  expect((await capture(page)).tones).toHaveLength(20);
  await click("Practice again");
  await expect(button(page, "Higher")).toBeEnabled();
  await expect(page.locator("#round-review")).toHaveCount(0);
  await click("End session");
  await page.getByRole("link", { name: "View history", exact: true }).click();
  const row = page.locator("main .record-row");
  await expect(row).toHaveCount(2);
  await expect(row.locator("summary .record-score").filter({ hasText: "50%" })).toHaveCount(1);
  expect((await capture(page)).tones).toHaveLength(22);
  expect((await capture(page)).mic).toBe(0);
});
