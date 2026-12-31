import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { expect, test, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";
import { quickBack } from "./quickBack";

const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const begin = (page: Page) => page.getByRole("button", { name: /Start and play/ });
const overview = (page: Page) => page.getByRole("link", { name: "Exit to Home", exact: true });

test.beforeEach(async ({ page }) => muteAndObserve(page));

test("both answers use one deadline, neutral controls, exact replay and immediate unscored feedback", async ({
  page,
}) => {
  test.setTimeout(140000);
  await page.goto("/");
  await openTrain(page);
  await page.getByRole("link", { name: "Beat practice", exact: true }).click();
  await expect(page).toHaveTitle(/Beat practice/);
  const main = page.locator("main");
  await expect(main).toContainText("The last gap");
  await expect(main).not.toContainText("Assessment");
  const before = await capture(page);
  expect(before.tones).toHaveLength(0);
  await page.evaluate(() => {
    const w = window as unknown as {
      audioNow: () => number;
      capture: { ended: number };
      ready: [number, number][];
    };
    w.ready = [];
    let previous = false;
    const observer = new MutationObserver(() => {
      const enabled = Array.from(document.querySelectorAll<HTMLButtonElement>("main button")).some(
        (b) => !b.disabled && b.textContent === "Early",
      );
      if (enabled && !previous) w.ready.push([w.audioNow(), w.capture.ended]);
      previous = enabled;
    });
    observer.observe(document.body, {
      subtree: true,
      childList: true,
      attributes: true,
      attributeFilter: ["disabled"],
    });
  });
  const first = button(page, "Early");
  const snapshots = [new Set<string>(), new Set<string>()];
  const schedule = async (replays = 0) => {
    await expect(first).toBeDisabled();
    await expect(button(page, "Late")).toBeDisabled();
    await expect(main.getByRole("button", { name: /Replay/ })).toBeDisabled();
    const snapshot = async () =>
      (await main.ariaSnapshot())
        .replace(/\d \/ 8/g, "# / 8")
        .replace(/Replay · \d\/2/g, "Replay · #/2");
    snapshots[0].add(await snapshot());
    await expect(main.locator("svg")).toHaveCount(0);
    await expect(first).toBeEnabled();
    // Compare the same controls across targets. Only an exhausted replay budget disables replay.
    if (replays < 2) snapshots[1].add(await snapshot());
    const replay = button(page, `Replay · ${replays}/2`);
    if (replays === 2) await expect(replay).toBeDisabled();
    else await expect(replay).toBeEnabled();
    await expect(main).not.toContainText(
      /Correct|Incorrect|came a quarter|The last gap|expected fifth beat/,
    );
    const log = await capture(page);
    const onsets = log.onsets.slice(-5);
    const early = onsets[4] - onsets[0] < 8 / 3;
    for (const [i, k] of [0, 1, 2, 3, early ? 3.75 : 4.25].entries()) {
      expect(onsets[i] - onsets[0]).toBeCloseTo((k * 2) / 3, 9);
      expect(log.zeros.slice(-5)[i] - onsets[i]).toBeCloseTo(0.06, 9);
      expect(log.stops.slice(-5)[i] - onsets[0]).toBeCloseTo(
        i === 4 ? 10 / 3 : (k * 2) / 3 + 0.06,
        9,
      );
    }
    const observed = await page.evaluate(
      () => (window as unknown as { ready: [number, number][] }).ready,
    );
    expect(observed.length * 5).toBe(log.tones.length);
    const [now, ended] = observed[observed.length - 1];
    expect(ended).toBe(log.tones.length);
    console.log(
      "Beat readiness (audio clock ms)",
      test.info().project.name,
      replays,
      early ? "early" : "late",
      (now - onsets[0]) * 1000,
    );
    return early;
  };
  let earlyCount = 0;
  await begin(page).press("Enter");
  await page.keyboard.down("Enter");
  await page.keyboard.down("Space");
  for (let i = 0; i < 8; i++) {
    if (i) await button(page, "Play next").click();
    const early = await schedule();
    if (early) earlyCount++;
    if (!i) {
      await page.keyboard.up("Space");
      await page.keyboard.up("Enter");
      await expect(main.getByRole("status")).toBeFocused();
      await traverse(page);
      await expect(first).toBeFocused();
      for (let j = 0; j < 2; j++) {
        await button(page, `Replay · ${j}/2`).click();
        expect(await schedule(j + 1)).toBe(early);
      }
      await expect(button(page, "Replay · 2/2")).toBeDisabled();
    }
    await first.click();
    await expect(main.getByRole("status")).toContainText(
      early ? "Correct · Early" : "Incorrect · Late",
    );
    await expect(main.getByRole("status")).toContainText(
      early ? "quarter beat early" : "quarter beat late",
    );
    await expect(main.locator("svg circle")).toHaveCount(5);
  }
  expect(earlyCount).toBe(4);
  for (const states of snapshots) expect([...states]).toHaveLength(1);
  await expect(main.getByRole("heading", { name: "Practice complete" })).toBeVisible();
  await expect(main).not.toContainText(/score|total|save|assessment|accuracy/i);
  const after = await capture(page);
  expect(after.writes).toEqual(before.writes);
  expect(after.mic).toBe(0);
  expect(after.tones).toEqual(Array(50).fill(440));
  expect(after.retired).toBe(50);
  expect(after.peaks).toHaveLength(50);
  expect(new Set(after.peaks).size).toBe(1);
  await button(page, "Back to instructions").click();
  await expect(begin(page)).toBeEnabled();
});

test("stop during the silent tail cannot enable an answer or resume the old question", async ({
  page,
}) => {
  await page.goto("/beat");
  await begin(page).click();
  const atStop = await page.evaluate(async () => {
    const w = window as unknown as {
      audioNow: () => number;
      capture: { onsets: number[]; ended: number };
    };
    while (!w.audioNow || !w.capture.onsets.length || w.audioNow() - w.capture.onsets[0] < 3)
      await new Promise(requestAnimationFrame);
    const controls = [...document.querySelectorAll<HTMLButtonElement>("main button")];
    const blocked = controls.filter((b) => b.disabled).length;
    const ended = w.capture.ended;
    controls.find((b) => b.textContent === "Stop practice")?.click();
    return { blocked, ended };
  });
  expect(atStop).toEqual({ blocked: 3, ended: 4 });
  await expect(page.locator("main")).toContainText("Unanswered · 8");
  await begin(page).click();
  await expect(button(page, "Late")).toBeEnabled();
  await button(page, "Late").click();
  await expect(button(page, "Play next")).toBeEnabled();
  await button(page, "Stop practice").click();
  await expect(page.locator("main")).toContainText("Unanswered · 7");
  expect((await capture(page)).retired).toBe(10);
});

for (const [route, second, count] of [
  ["/beat", "Late", 5],
  ["/patterns", "Different", 8],
  ["/intervals", "Larger · Perfect fifth · 7 semitones", 2],
] as const) {
  test.describe(route, () => {
    test("volume, hidden, suspension, page exit and immediate Back discard the active exercise", async ({
      page,
    }) => {
      await page.goto(route);
      for (const [i, cause] of ["volume", "hidden", "suspend", "exit", "route"].entries()) {
        await begin(page).click();
        await expect.poll(async () => (await capture(page)).tones.length).toBe((i + 1) * count);
        if (cause === "route") await quickBack(overview(page), "/", route);
        if (cause === "volume") {
          await button(page, "Volume").click();
          await page.getByRole("slider").press("ArrowRight");
          await button(page, "Volume").click();
        }
        if (cause === "hidden")
          await page.evaluate(() => {
            Object.defineProperty(document, "hidden", { value: true, configurable: true });
            document.dispatchEvent(new Event("visibilitychange"));
            Reflect.deleteProperty(document, "hidden");
          });
        if (cause === "suspend") {
          await expect(button(page, second)).toBeEnabled();
          await page.evaluate(() =>
            (window as unknown as { suspendAudio: () => Promise<void> }).suspendAudio(),
          );
        }
        if (cause === "exit")
          await page.evaluate(() =>
            window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true })),
          );
        await expect(begin(page)).toBeEnabled();
        await expect(page.locator("main")).not.toContainText(/Correct|Incorrect|Practice complete/);
        expect((await capture(page)).retired).toBe((i + 1) * count);
      }
    });

    test("a withheld unlock cannot start after Back or after timeout", async ({ page }) => {
      await page.goto(route);
      await page.evaluate(() => {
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
      await begin(page).click();
      await expect(button(page, second)).toBeDisabled();
      await quickBack(overview(page), "/", route);
      await begin(page).click();
      const message =
        route === "/intervals"
          ? "Could not finish. Check audio output and try again."
          : "Playback did not finish. Check audio output and try again.";
      await expect(page.locator("main").getByRole("status")).toContainText(message);
      await expect(page.locator("main")).toContainText("Unanswered · 8");
      const count = await page.evaluate(() => {
        const callbacks = (window as unknown as { releases: (() => void)[] }).releases;
        for (const release of callbacks) release();
        return callbacks.length;
      });
      expect(count).toBe(2);
      await expect(begin(page)).toBeEnabled();
      expect((await capture(page)).tones).toHaveLength(0);
    });
  });
}

test("Chinese mobile practice preserves keyboard control and visible feedback", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.goto("/beat");
  await expect(page.locator("main")).toContainText("等待时间");
  await page.getByRole("button", { name: /开始并播放/ }).press("Enter");
  await expect(button(page, "早了")).toBeEnabled();
  await traverse(page);
  await expect(button(page, "早了")).toBeFocused();
  await page.keyboard.press("Enter");
  await expect(page.locator("main")).toContainText("四分之一拍");
  await expect(button(page, "播放下一题")).toBeEnabled();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "停止练习").click();
  await expect(page.locator("main")).toContainText("未作答题数 · 7");
});

test("repeating a finished practice starts one new block with a fresh replay budget", async ({
  page,
}) => {
  await page.goto("/beat");
  await begin(page).click();
  for (let i = 0; i < 8; i++) {
    if (i) await button(page, "Play next").dblclick({ delay: 60 });
    const early = button(page, "Early");
    if (i === 7) await early.dblclick({ delay: 60 });
    else await early.click();
  }
  const again = button(page, "Practice again");
  await expect(again).toBeEnabled();
  expect((await capture(page)).tones).toHaveLength(40);
  await again.dblclick({ delay: 60 });
  await expect(button(page, "Late")).toBeEnabled();
  await expect(button(page, "Replay · 0/2")).toBeEnabled();
  await expect(page.locator("main")).toContainText("1 / 8");
  expect((await capture(page)).tones).toHaveLength(45);
  await button(page, "Stop practice").click();
});
