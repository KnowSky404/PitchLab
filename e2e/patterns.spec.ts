import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { expect, test, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";

const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const begin = (page: Page) => page.getByRole("button", { name: /Start and play/ });
const open = (page: Page, name: string) => page.getByRole("link", { name, exact: true }).click();

test.beforeEach(async ({ page }) => muteAndObserve(page));

test("all rhythm pairs use neutral controls, the same deadline and exact replays", async ({
  page,
}) => {
  test.setTimeout(150000);
  await page.goto("/");
  await openTrain(page);
  await open(page, "Rhythm patterns");
  await expect(page).toHaveTitle(/Rhythm patterns/);
  const main = page.locator("main");
  await expect(main).toContainText("A close pair");
  await expect(main).not.toContainText(/assessment/i);
  const before = await capture(page);
  expect(before.tones).toHaveLength(0);
  await page.evaluate(() => {
    const w = window as unknown as {
      audioNow: () => number;
      capture: { ended: number };
      ready: [number, number][];
    };
    w.ready = [];
    let active = false;
    new MutationObserver(() => {
      const enabled = [...document.querySelectorAll<HTMLButtonElement>("main button")].some(
        (b) => b.textContent === "Same" && !b.disabled,
      );
      if (enabled && !active) w.ready.push([w.audioNow(), w.capture.ended]);
      active = enabled;
    }).observe(document.body, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: ["disabled"],
    });
  });
  const playing = new Set<string>(),
    ready = new Set<string>();
  const snapshot = async () =>
    (await main.ariaSnapshot())
      .replace(/\d \/ 8/g, "# / 8")
      .replace(/Replay · \d\/2/g, "Replay · #/2");
  const first = button(page, "Same");
  const second = button(page, "Different");
  async function listen(replay = 0) {
    const again = button(page, `Replay · ${replay}/2`);
    await expect(first).toBeDisabled();
    await expect(second).toBeDisabled();
    await expect(again).toBeDisabled();
    playing.add(await snapshot());
    await expect(main.locator("svg")).toHaveCount(0);
    await expect(first).toBeEnabled();
    await expect(second).toBeEnabled();
    if (replay === 2) await expect(again).toBeDisabled();
    else {
      await expect(again).toBeEnabled();
      ready.add(await snapshot());
    }
    await expect(main.locator("svg")).toHaveCount(0);
    await expect(main).not.toContainText(
      /Correct|Incorrect|First group|Second group|Steady|Third pulse/,
    );
    const log = await capture(page);
    const times = log.onsets.slice(-8);
    const a = times[2] - times[0] < 1.5 ? "A" : "B";
    const b = times[6] - times[4] < 1.5 ? "A" : "B";
    for (const [i, k] of [0, 1, a === "A" ? 2 : 2.5, 3, 5, 6, b === "A" ? 7 : 7.5, 8].entries()) {
      expect(times[i] - times[0]).toBeCloseTo((k * 2) / 3, 9);
      expect(log.zeros.slice(-8)[i] - times[i]).toBeCloseTo(0.06, 9);
      expect(log.stops.slice(-8)[i] - times[0]).toBeCloseTo(i === 7 ? 6 : (k * 2) / 3 + 0.06, 9);
    }
    const observations = await page.evaluate(
      () => (window as unknown as { ready: [number, number][] }).ready,
    );
    expect(observations.length * 8).toBe(log.tones.length);
    const [time, ended] = observations[observations.length - 1];
    expect(ended).toBe(log.tones.length);
    console.log(
      "Pattern readiness (audio clock ms)",
      test.info().project.name,
      replay,
      a + b,
      (time - times[0]) * 1000,
    );
    return a + b;
  }
  const pairs: string[] = [];
  await begin(page).press("Enter");
  await page.keyboard.down("Enter");
  await page.keyboard.down("Space");
  for (let i = 0; i < 8; i++) {
    if (i) await button(page, "Play next").click();
    const pair = await listen();
    pairs.push(pair);
    if (!i) {
      await page.keyboard.up("Space");
      await page.keyboard.up("Enter");
      await expect(main.getByRole("status")).toBeFocused();
      await traverse(page);
      await expect(first).toBeFocused();
      for (let n = 0; n < 2; n++) {
        await button(page, `Replay · ${n}/2`).click();
        expect(await listen(n + 1)).toBe(pair);
      }
    }
    const match = pair[0] === pair[1];
    const chooseSame = i % 2 === 0;
    await (chooseSame ? first : second).click();
    const status = main.getByRole("status");
    await expect(status.getByRole("heading")).toHaveText(
      `${chooseSame === match ? "Correct" : "Incorrect"} · ${match ? "Same" : "Different"}`,
    );
    for (const [j, label] of ["First group", "Second group"].entries()) {
      const steady = pair[j] === "A";
      await expect(status).toContainText(
        `${label} · ${steady ? "Steady" : "Third pulse half a beat late"}`,
      );
      await expect(status.locator("svg").nth(j).locator("circle").last()).toHaveAttribute(
        "cx",
        steady ? "208" : "256",
      );
    }
  }
  expect(pairs.sort()).toEqual(["AA", "AA", "AB", "AB", "BA", "BA", "BB", "BB"]);
  expect(playing.size).toBe(1);
  expect(ready.size).toBe(1);
  await expect(main.getByRole("heading", { name: "Practice complete" })).toBeVisible();
  await expect(main).not.toContainText(/score|total|save|assessment|accuracy/i);
  const after = await capture(page);
  expect(after.writes).toEqual(before.writes);
  expect(after.mic).toBe(0);
  expect(after.tones).toEqual(Array(80).fill(440));
  expect(after.retired).toBe(80);
  expect(after.peaks).toHaveLength(80);
  for (const peak of after.peaks) expect(peak).toBeCloseTo(0.042, 6);
  await button(page, "Back to instructions").click();
  await expect(begin(page)).toBeEnabled();
});

test("stop during either pause discards all voices and switching exercises starts fresh", async ({
  page,
}) => {
  for (const [time, count] of [
    [2.4, 4],
    [5.6, 7],
  ]) {
    await page.goto("/patterns");
    await begin(page).click();
    const stopped = await page.evaluate(async (time) => {
      const w = window as unknown as {
        audioNow: () => number;
        capture: { onsets: number[]; ended: number };
      };
      while (!w.audioNow || !w.capture.onsets.length || w.audioNow() - w.capture.onsets[0] < time)
        await new Promise(requestAnimationFrame);
      const buttons = [...document.querySelectorAll<HTMLButtonElement>("main button")];
      const blocked = buttons.filter((b) => b.disabled).length;
      const ended = w.capture.ended;
      buttons.find((b) => b.textContent === "Stop practice")?.click();
      return { blocked, ended };
    }, time);
    expect(stopped).toEqual({ blocked: 3, ended: count });
    await expect(page.locator("main")).toContainText("Unanswered · 8");
    expect((await capture(page)).retired).toBe(8);
  }
  await begin(page).click();
  await expect.poll(async () => (await capture(page)).tones.length).toBe(16);
  await open(page, "Exit to Home");
  await openTrain(page);
  await open(page, "Beat practice");
  await begin(page).click();
  await expect(button(page, "Early")).toBeEnabled();
  await open(page, "Exit to Home");
  await openTrain(page);
  await open(page, "Rhythm patterns");
  await expect(begin(page)).toBeEnabled();
  await expect(page.locator("main")).not.toContainText(/Unanswered|Correct|Incorrect/);
  expect((await capture(page)).retired).toBe(21);
});

test("Chinese mobile feedback describes both groups without relying on the diagrams", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.goto("/patterns");
  await page.getByRole("button", { name: /开始并播放/ }).press("Enter");
  await expect(button(page, "相同")).toBeEnabled();
  await traverse(page);
  await expect(button(page, "相同")).toBeFocused();
  await page.keyboard.press("Enter");
  const main = page.locator("main");
  await expect(main).toContainText("第一组");
  await expect(main).toContainText("第二组");
  await expect(main.locator("svg[aria-hidden=true]")).toHaveCount(2);
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "停止练习").click();
  await expect(main).toContainText("未作答题数 · 7");
});
