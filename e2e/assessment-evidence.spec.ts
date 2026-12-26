import { expect, test } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { direction, generate, protocol } from "../src/domain/training/protocol";

function fixture(id: string, completed: boolean) {
  const p = protocol("assessment", 100);
  const time = new Date(0).toISOString();
  return {
    schemaVersion: 1,
    appVersion: "fixture",
    sessionId: id,
    module: "direction",
    status: completed ? "completed" : "abandoned",
    protocol: p,
    volume: 35,
    gain: (p.peakGain * 35) / 100,
    volumeChange: null,
    startedAt: time,
    endedAt: time,
    durationMs: 30000,
    trials: generate(p, () => 0.25)
      .slice(0, completed ? 20 : 1)
      .map((pair, i) => ({
        ...pair,
        order: i + 1,
        trialId: `${id}-${i + 1}`,
        response: "higher",
        correct: direction(pair) === "higher",
        responseTimeMs: 200,
        replayCount: 0,
        valid: true,
        reason: null,
      })),
  };
}

test("History reports filtered evidence without changing legacy backup data", async ({ page }) => {
  const sessions = [fixture("full", true), fixture("partial", false)];
  await page.goto("/history");
  page.once("dialog", (dialog) => dialog.accept());
  await page.getByLabel("导入 JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(JSON.stringify({ exportVersion: 1, schemaVersion: 1, sessions })),
  });
  await expect(page.getByText("导入完成")).toBeVisible();
  const panel = page.getByRole("region", { name: "音高辨别 · 固定难度测评" });
  await expect(panel).toContainText("50.0% (10/20)");
  await expect(panel).toContainText("29.9%–70.1%");
  await expect(panel).toContainText("已作答 1 · 缺答 19");
  await page.getByLabel("状态").selectOption("abandoned");
  await expect(panel).toHaveCount(0);
  await page.getByLabel("状态").selectOption("completed");
  await expect(panel).toContainText("完整测评 1");
  await expect(panel).not.toContainText("缺答");
  await page.getByLabel("状态").selectOption("");
  const download = page.waitForEvent("download");
  await page.getByRole("button", { name: "所选 JSON" }).click();
  const backup = JSON.parse(await readFile(await (await download).path(), "utf8"));
  expect(backup).toMatchObject({ exportVersion: 1, schemaVersion: 1, skipped: 0 });
  expect(backup.sessions).toHaveLength(2);
  for (const row of sessions) expect(backup.sessions).toContainEqual(expect.objectContaining(row));

  await page.setViewportSize({ width: 320, height: 700 });
  await page.evaluate(() => localStorage.setItem("pitchlab.language", "en"));
  await page.reload();
  const english = page.getByRole("region", { name: "Pitch Direction · Fixed-level assessments" });
  await expect(english).toContainText("95% Wilson interval 29.9%–70.1%");
  await expect(english).toContainText("independent answers");
  expect(await english.evaluate((el) => el.scrollWidth <= el.clientWidth)).toBe(true);
});
