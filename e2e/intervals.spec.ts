import { openTrain } from "./navigation";
import { traverse } from "./keyboardTraversal";
import { expect, test, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";

const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const begin = (page: Page) => page.getByRole("button", { name: /Start and play/ });
const labels = {
  3: "Smaller · Minor third",
  5: "Middle · Perfect fourth",
  7: "Larger · Perfect fifth",
};
type Steps = keyof typeof labels;
const nameOf = (steps: Steps) => `${labels[steps]} · ${steps} semitones`;

test.beforeEach(async ({ page }) => muteAndObserve(page));

for (const size of [2, 3])
  test(`intervals with ${size} choices conceal answers and replay the same rising pair`, async ({
    page,
  }) => {
    await page.goto("/");
    await openTrain(page);
    await page.getByRole("link", { name: "Interval practice", exact: true }).click();
    await expect(page).toHaveTitle(/Interval practice/);
    const main = page.locator("main");
    await expect(main).toContainText("second tone can reveal");
    await expect(main).not.toContainText("Assessment");
    if (size === 3) await button(page, "Three choices").click();
    await expect(main).toContainText(size === 3 ? "33⅓%" : "50%");
    const before = await capture(page);
    expect(before.tones).toHaveLength(0);
    const choices: Steps[] = size === 2 ? [3, 7] : [3, 5, 7];
    const counts = { 3: 0, 5: 0, 7: 0 };
    const first = button(page, nameOf(3));
    const snapshots = new Set<string>();
    const status = main.getByRole("status");
    const replay = (k: number) => button(page, `Replay · ${k}/2`);
    await page.evaluate(() => {
      const w = window as unknown as {
        capture: { ended: number };
        observed: number[];
        blocked: boolean[];
      };
      w.observed = [];
      w.blocked = [];
      let previous = "";
      new MutationObserver(() => {
        const root = document.querySelector("main");
        const answers = Array.from(
          root?.querySelectorAll<HTMLButtonElement>("button") ?? [],
        ).filter((b) => b.textContent?.includes("semitones"));
        const phase = !answers.length ? "" : answers[0].disabled ? "playing" : "ready";
        if (phase !== previous && phase === "playing")
          w.blocked.push(
            answers.every((b) => b.disabled) &&
              !root?.querySelector("svg") &&
              !!root?.querySelector("button:disabled"),
          );
        if (phase !== previous && phase === "ready") w.observed.push(w.capture.ended);
        previous = phase;
      }).observe(document.body, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ["disabled"],
      });
    });
    async function listen(n = 0) {
      await expect(first).toBeEnabled();
      for (const s of choices) await expect(button(page, nameOf(s))).toBeEnabled();
      if (size === 2) await expect(button(page, nameOf(5))).toHaveCount(0);
      if (n === 2) await expect(replay(n)).toBeDisabled();
      else await expect(replay(n)).toBeEnabled();
      await expect(main.locator("svg")).toHaveCount(0);
      await expect(main).not.toContainText(/Hz|cents|Your choice|Correct|Incorrect/);
      if (n === 0) snapshots.add((await main.ariaSnapshot()).replace(/\d+ \/ (8|12)/g, "# / n"));
      const log = await capture(page);
      expect(log.ended).toBe(log.tones.length);
      const [a, b] = log.tones.slice(-2);
      const [start, second] = log.onsets.slice(-2);
      const midi = 69 + 12 * Math.log2(a / 440);
      expect(midi).toBeCloseTo(Math.round(midi), 9);
      expect(Math.round(midi)).toBeGreaterThanOrEqual(48);
      expect(Math.round(midi)).toBeLessThanOrEqual(71);
      const target = choices.find((k) => Math.abs(b / a - 2 ** (k / 12)) < 1e-10);
      if (!target) throw Error("Unexpected ascending ratio");
      expect(second - start).toBeCloseTo(0.6, 9);
      for (const [i, time] of [start, second].entries()) {
        expect(log.stops.slice(-2)[i] - time).toBeCloseTo(0.4, 9);
        expect(log.zeros.slice(-2)[i] - time).toBeCloseTo(0.4, 9);
        expect(log.peaks.slice(-2)[i]).toBeCloseTo(0.042, 9);
      }
      return { a, b, target };
    }
    await begin(page).press("Enter");
    await page.keyboard.down("Enter");
    await page.keyboard.down("Space");
    for (let i = 0; i < 4 * size; i++) {
      if (i) await button(page, "Play next").click();
      const answer = await listen();
      counts[answer.target]++;
      if (!i) {
        await page.keyboard.up("Space");
        await page.keyboard.up("Enter");
        await expect(status).toBeFocused();
        await traverse(page);
        await expect(first).toBeFocused();
        for (let j = 0; j < 2; j++) {
          await replay(j).click();
          expect(await listen(j + 1)).toEqual(answer);
        }
      }
      const choice = i % 2 ? answer.target : choices.find((k) => k !== answer.target);
      if (!choice) throw Error("Expected two or more choices");
      await button(page, nameOf(choice)).click();
      const correct = choice === answer.target;
      await expect(status.getByRole("heading")).toHaveText(
        `${correct ? "Correct" : "Incorrect"} · ${labels[answer.target]}`,
      );
      await expect(status).toContainText(
        `${answer.target} semitones · ${answer.target * 100} cents`,
      );
      if (!correct) await expect(status).toContainText(`Your choice · ${labels[choice]}`);
      await expect(status.locator('circle[r="8"]').last()).toHaveAttribute(
        "cx",
        String(12 + answer.target * 40),
      );
    }
    expect(counts).toEqual({ 3: 4, 5: size === 3 ? 4 : 0, 7: 4 });
    expect(snapshots.size).toBe(1);
    await expect(main.getByRole("heading", { name: "Practice complete" })).toBeVisible();
    await expect(main).not.toContainText(/total|score|save|accuracy|assessment/i);
    const after = await capture(page);
    expect(after.writes).toEqual(before.writes);
    expect(after.mic).toBe(0);
    const plays = 4 * size + 2;
    expect(after.tones).toHaveLength(2 * plays);
    expect(after.retired).toBe(2 * plays);
    const state = await page.evaluate(() => {
      const w = window as unknown as { observed: number[]; blocked: boolean[] };
      return { observed: w.observed, blocked: w.blocked };
    });
    expect(state.observed).toEqual(Array.from({ length: plays }, (_, i) => 2 * (i + 1)));
    expect(state.blocked).toEqual(Array(plays).fill(true));
    await button(page, "Back to instructions").click();
    await expect(begin(page)).toBeEnabled();
  });

test("interrupted twelve-question practice resets without a stale count or answer on switching sets", async ({
  page,
}) => {
  await page.goto("/intervals");
  await button(page, "Three choices").click();
  await begin(page).click();
  await expect(button(page, nameOf(5))).toBeEnabled();
  await button(page, nameOf(5)).click();
  await button(page, "Play next").click();
  await button(page, "Stop practice").click();
  const main = page.locator("main");
  await expect(main).toContainText("Unanswered · 11");
  await button(page, "Two choices").click();
  await expect(main).not.toContainText("Unanswered");
  await begin(page).click();
  await expect(button(page, nameOf(3))).toBeEnabled();
  await expect(main).toContainText("1 / 8");
  await expect(button(page, nameOf(5))).toHaveCount(0);
  await expect(main.locator("svg")).toHaveCount(0);
  await button(page, "Stop practice").click();
  await expect(main).toContainText("Unanswered · 8");
  expect((await capture(page)).retired).toBe(6);
});

test("Chinese interval practice wraps at 320 px and supports keyboard feedback", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 760 });
  await page.goto("/");
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "zh-CN"));
  await page.goto("/intervals");
  await button(page, "三选一").press("Enter");
  await expect(page.locator("main")).toContainText("33⅓%");
  await page.getByRole("button", { name: /开始并播放/ }).press("Enter");
  const first = page.getByRole("button", { name: /小三度/ });
  await expect(first).toBeEnabled();
  await traverse(page);
  await expect(first).toBeFocused();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await page.keyboard.press("Enter");
  await expect(page.locator("main")).toContainText("音分");
  await expect(button(page, "播放下一题")).toBeEnabled();
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "停止练习").click();
  await expect(page.locator("main")).toContainText("未作答题数 · 11");
});
