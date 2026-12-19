import { expect, test } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { protocol, generate, direction } from "../src/domain/training/protocol";

test("unfinished assessments show progress only in History and recent activity", async ({
  page,
}) => {
  const p = protocol("assessment", 100);
  const [first, second] = generate(p, () => 0.25);
  const time = new Date(0).toISOString();
  const rows = (["incomplete", "abandoned", "invalid"] as const).map((status) => ({
    schemaVersion: 1,
    appVersion: "fixture",
    sessionId: status,
    module: "direction",
    status,
    protocol: p,
    volume: 35,
    gain: (p.peakGain * 35) / 100,
    volumeChange: null,
    startedAt: time,
    endedAt: status === "incomplete" ? null : time,
    durationMs: 3000,
    trials: [
      {
        ...first,
        order: 1,
        trialId: status + "-1",
        response: "higher",
        correct: direction(first) === "higher",
        responseTimeMs: 200,
        replayCount: 0,
        valid: true,
        reason: null,
      },
      {
        ...second,
        order: 2,
        trialId: status + "-2",
        response: null,
        correct: null,
        responseTimeMs: null,
        replayCount: 0,
        valid: false,
        reason:
          status === "invalid" ? "cancelled" : status === "abandoned" ? "abandoned" : "pending",
      },
    ],
  }));
  await page.goto("/history");
  page.once("dialog", (d) => d.accept());
  await page.getByLabel("导入 JSON").setInputFiles({
    name: "synthetic.json",
    mimeType: "application/json",
    buffer: Buffer.from(JSON.stringify({ exportVersion: 1, schemaVersion: 1, sessions: rows })),
  });
  await expect(page.getByText("导入完成")).toBeVisible();
  for (const path of ["/history", "/"]) {
    await page.goto(path);
    const details = page.locator("details");
    await expect(details).toHaveCount(3);
    await expect(details.locator("table, .summary")).toHaveCount(0);
    for (const row of await details.all()) {
      await expect(row.locator("summary")).toContainText("已作答 1 / 20");
      await row.locator("summary").click();
      await expect(row).toContainText("完成测评后");
      await expect(row).not.toContainText(/正确率|答对|更高|更低|→|Hz|%/);
      await expect(row.getByRole("button", { name: "删除记录" })).toBeVisible();
      await expect(row.getByRole("button", { name: "本次 JSON" })).toBeVisible();
    }
  }
  await page.goto("/history");
  await page.getByLabel("状态").selectOption("abandoned");
  await expect(page.locator("summary")).toHaveCount(1);
  await expect(page.getByText(/CSV .*JSON/)).toBeVisible();
  const trials = page.waitForEvent("download");
  await page.getByRole("button", { name: "逐题 CSV" }).click();
  const [header, ...attempts] = (await readFile(await (await trials).path(), "utf8")).split("\r\n");
  expect(attempts).toHaveLength(2);
  for (const field of ["firstHz", "secondHz", "signedCents", "response", "correct"]) {
    const column = header.split(",").indexOf(field);
    expect(column).toBeGreaterThan(-1);
    for (const attempt of attempts) expect(attempt.split(",")[column]).toBe('""');
  }
  const download = page.waitForEvent("download");
  await page.getByRole("button", { name: "所选 JSON" }).click();
  const backup = JSON.parse(await readFile(await (await download).path(), "utf8"));
  expect(backup.sessions).toHaveLength(1);
  expect(backup.sessions[0]).toMatchObject(rows[1]);
});
