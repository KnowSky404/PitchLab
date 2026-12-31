import { quickBack } from "./quickBack";
import { expect, test, type Page } from "@playwright/test";
import { readFile } from "node:fs/promises";
import { execFileSync } from "node:child_process";
import type { Attempt } from "../src/storage/exercises/format";
const [pitch, gain]: Attempt[] = JSON.parse(
  execFileSync(
    "bun",
    [
      "-e",
      `import {fixture} from "./tests/fixtures/comparisons";console.log(JSON.stringify([fixture(100,"assessment",1,2**31),fixture("gain","practice",2)]))`,
    ],
    { encoding: "utf8" },
  ),
);
const file = (...attempts: unknown[]) => ({
  name: "synthetic.json",
  mimeType: "application/json",
  buffer: Buffer.from(
    JSON.stringify({
      format: "pitchlab-exercises",
      version: 1,
      exportedAt: pitch.endedAt,
      attempts,
    }),
  ),
});
const button = (p: Page, name: string) => p.getByRole("button", { name, exact: true });
const permission = (p: Page) => p.getByRole("checkbox", { name: /Allow access/ });
const upload = (p: Page) => p.locator('input[type="file"]');
async function open(p: Page, n: number) {
  await permission(p).check();
  await button(p, "Read local records").click();
  await expect(p.locator("main")).toContainText(`Local total ${n} · Selected 0`);
  await expect(p.getByRole("article")).toHaveCount(n);
}
async function restore(p: Page, add: number, duplicate: number) {
  await upload(p).setInputFiles(file(pitch, gain));
  await expect(p.locator("main")).toContainText(`Additions ${add} · Identical ${duplicate}`);
  await button(p, "Confirm restore").click();
  await expect(p.locator("main")).toContainText("Change committed.");
  await expect(permission(p)).not.toBeChecked();
}
async function download(p: Page, scope: string) {
  const [d] = await Promise.all([
    p.waitForEvent("download"),
    button(p, `Export ${scope} JSON`).click(),
  ]);
  return JSON.parse(await readFile(await d.path(), "utf8"));
}
test.beforeEach(async ({ page }) => {
  await page.addInitScript(() => localStorage.setItem("pitchlab.language", "en"));
  await page.goto("/comparisons");
  await expect(permission(page)).not.toBeChecked();
  await expect(button(page, "Read local records")).toBeDisabled();
});
test("separate history, filtered downloads, delete, clear, restore and duplicate accounting", async ({
  page,
}) => {
  await page.setViewportSize({ width: 320, height: 790 });
  await open(page, 0);
  await restore(page, 2, 0);
  await open(page, 2);
  await restore(page, 0, 2);
  await open(page, 2);
  const mode = page.getByRole("combobox", { name: "Session mode" });
  const task = page.getByRole("combobox", { name: "Exercise" });
  await mode.selectOption("assessment");
  await expect(page.getByRole("article")).toHaveCount(1);
  await expect(page.getByRole("article")).toContainText("12/24 · 50.0%");
  await page.getByRole("article").getByRole("checkbox").check();
  expect((await download(page, "selected")).attempts).toEqual([pitch]);
  expect((await download(page, "all")).attempts).toEqual([pitch, gain]);
  await button(page, "Delete block").click();
  await task.selectOption("gain");
  await expect(button(page, "Confirm delete")).toHaveCount(0);
  await expect(page.getByRole("article")).toHaveCount(0);
  await mode.selectOption("practice");
  await expect(button(page, "Export selected JSON")).toBeDisabled();
  await expect(page.getByRole("article")).toContainText("6/12 · 50.0%");
  expect(await page.evaluate(() => document.documentElement.scrollWidth)).toBeLessThanOrEqual(320);
  await button(page, "Delete block").click();
  await button(page, "Confirm delete").click();
  await expect(page.locator("main")).toContainText("Change committed.");
  await open(page, 1);
  await restore(page, 1, 1);
  await open(page, 2);
  await task.selectOption("gain");
  await button(page, "Clear all comparison records").click();
  await expect(page.locator("main")).toContainText("Local total 2 → 0");
  await button(page, "Confirm clear all").click();
  await expect(page.locator("main")).toContainText("Change committed.");
  await open(page, 0);
});
test("revoked, replaced, hidden and stale confirmations cannot change local records", async ({
  page,
}) => {
  await open(page, 0);
  await upload(page).setInputFiles(file(pitch, gain));
  const confirm = button(page, "Confirm restore");
  await expect(confirm).toBeVisible();
  await upload(page).setInputFiles(file(pitch));
  await expect(page.locator("main")).toContainText("Additions 1");
  await permission(page).uncheck();
  await expect(confirm).toHaveCount(0);
  await open(page, 0);
  await restore(page, 2, 0);
  await open(page, 2);
  const clear = button(page, "Clear all comparison records");
  const remove = button(page, "Confirm clear all");
  await clear.click();
  await page.getByRole("article").first().getByRole("checkbox").check();
  await expect(remove).toHaveCount(0);
  await clear.click();
  await page.evaluate(() => {
    Object.defineProperty(document, "hidden", { value: true, configurable: true });
    document.dispatchEvent(new Event("visibilitychange"));
    Reflect.deleteProperty(document, "hidden");
  });
  await expect(remove).toHaveCount(0);
  await open(page, 2);
  await clear.click();
  await page.getByRole("link", { name: "Pitch and amplitude", exact: true }).click();
  await page.goBack();
  await expect(remove).toHaveCount(0);
  await open(page, 2);
  await clear.click();
  // Direct IDB mutation deliberately bypasses the advisory cross-tab message.
  await page.evaluate(async (id) => {
    await new Promise<void>((resolve, reject) => {
      const request = indexedDB.open("pitchlab-exercises");
      request.onsuccess = () => {
        const tx = request.result.transaction("attempts", "readwrite");
        tx.objectStore("attempts").delete(id);
        tx.oncomplete = () => {
          request.result.close();
          resolve();
        };
        tx.onabort = () => reject(Error("fixture"));
      };
    });
  }, gain.attemptId);
  await remove.click();
  await expect(page.getByRole("alert")).toContainText("Could not verify");
  await open(page, 1);
  expect((await download(page, "all")).attempts).toEqual([pitch]);
});
test("tampering and conflicts reject the entire file and legacy clear leaves comparisons intact", async ({
  page,
}) => {
  await open(page, 0);
  await upload(page).setInputFiles(file(pitch));
  await button(page, "Confirm restore").click();
  await expect(page.locator("main")).toContainText("Change committed.");
  for (const bad of [
    { ...pitch, score: 1 },
    { ...pitch, durationMs: 49000 },
    { ...pitch, protocolId: "pitch-direction" },
  ]) {
    await open(page, 1);
    await upload(page).setInputFiles(file(gain, bad));
    await expect(page.getByRole("alert")).toContainText("Could not verify");
    await expect(button(page, "Confirm restore")).toHaveCount(0);
  }
  await page.goto("/settings");
  page.once("dialog", (dialog) => dialog.accept());
  await page.getByRole("button", { name: "Clear history" }).click();
  await page.goto("/comparisons");
  await open(page, 1);
  expect((await download(page, "all")).attempts).toEqual([pitch]);
});

test("picker dismissal, peer notification and persisted page exit remove reviewed data", async ({
  page,
}) => {
  await open(page, 0);
  await restore(page, 2, 0);
  await open(page, 2);
  const confirm = button(page, "Confirm restore");
  await upload(page).setInputFiles(file(pitch));
  await expect(confirm).toBeVisible();
  // Cancel the file input activation before a new file is selected.
  await upload(page).evaluate((input) => {
    input.addEventListener("click", (e) => e.preventDefault(), { once: true });
    if (!(input instanceof HTMLInputElement)) throw Error("Expected picker");
    input.click();
    input.dispatchEvent(new Event("cancel", { bubbles: true }));
  });
  await expect(confirm).toHaveCount(0);
  await button(page, "Clear all comparison records").click();
  await page.evaluate(() => {
    const peer = new BroadcastChannel("pitchlab-exercises");
    peer.postMessage("changed");
    peer.close();
  });
  await expect(permission(page)).not.toBeChecked();
  await expect(page.getByRole("article")).toHaveCount(0);
  await open(page, 2);
  await button(page, "Clear all comparison records").click();
  const exposed = await page.evaluate(() => {
    window.dispatchEvent(new PageTransitionEvent("pagehide", { persisted: true }));
    const visible =
      !!document.querySelector("article") ||
      document.body.textContent.includes("Confirm clear all");
    window.dispatchEvent(new PageTransitionEvent("pageshow", { persisted: true }));
    return visible;
  });
  expect(exposed).toBe(false);
  await expect(permission(page)).not.toBeChecked();
  await open(page, 2);
});

test("immediate Back revokes a pending clear and its one-time permission", async ({ page }) => {
  await open(page, 0);
  await restore(page, 2, 0);
  await open(page, 2);
  await button(page, "Clear all comparison records").click();
  const confirm = button(page, "Confirm clear all");
  await expect(confirm).toBeVisible();
  await quickBack(
    page.getByRole("link", { name: "Pitch and amplitude", exact: true }),
    "/compare",
    "/comparisons",
  );
  await expect(permission(page)).not.toBeChecked();
  await expect(confirm).toHaveCount(0);
  await expect(button(page, "Read local records")).toBeDisabled();
  await open(page, 2);
  expect((await download(page, "all")).attempts).toEqual([pitch, gain]);
});

test("mixed writer versions round-trip exactly and invalid additions leave them intact", async ({
  page,
}) => {
  const versions = [
    "00.05.0",
    "0.3.0-dev.01",
    "0.5.0-alpha.0",
    "0.5.0-beta.1",
    "0.5.0-beta.2",
    "0.5.0-rc.12",
    "0.5.0",
  ];
  const rows = versions.flatMap((appVersion, index) =>
    [pitch, gain].map((row, offset) => ({
      ...row,
      attemptId: row.attemptId.slice(0, -2) + String(10 + index * 2 + offset),
      appVersion,
    })),
  );
  await open(page, 0);
  await upload(page).setInputFiles(file(...rows));
  await button(page, "Confirm restore").click();
  await expect(page.locator("main")).toContainText("Change committed.");
  await page.reload();
  await open(page, rows.length);
  const saved = await download(page, "all");
  expect(saved.attempts).toEqual(rows);
  await upload(page).setInputFiles(file(...saved.attempts));
  await expect(page.locator("main")).toContainText(`Additions 0 · Identical ${rows.length}`);
  for (const bad of [
    { ...gain, appVersion: "0.5.0-beta.01" },
    { ...rows[0], appVersion: "0.5.0" },
  ]) {
    await upload(page).setInputFiles(file(pitch, bad));
    await expect(page.getByRole("alert")).toContainText("Could not verify");
    await expect(button(page, "Confirm restore")).toHaveCount(0);
    await page.reload();
    await open(page, rows.length);
    expect((await download(page, "all")).attempts).toEqual(rows);
  }
});

test("delete and clear previews preserve position, scope and cancel focus", async ({ page }) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await open(page, 0);
  await restore(page, 2, 0);
  await open(page, 2);
  await page.getByRole("combobox", { name: "Session mode" }).selectOption("assessment");
  const row = page.getByRole("article");
  await row.getByRole("checkbox").check();
  for (const clear of [false, true]) {
    const trigger = button(page, clear ? "Clear all comparison records" : "Delete block");
    await trigger.evaluate((el) => el.scrollIntoView({ block: "center" }));
    const position = () => trigger.evaluate((el) => [scrollY, el.getBoundingClientRect().top]);
    const initial = await position();
    const stable = async () => {
      const now = await position();
      for (const [i, value] of now.entries())
        expect(Math.abs(value - initial[i])).toBeLessThanOrEqual(1);
    };
    await trigger.click();
    const dialog = page.getByRole("dialog");
    await expect(dialog).toContainText("cannot be undone");
    await expect(dialog).toContainText(clear ? "Local total 2 → 0" : pitch.attemptId);
    if (clear) await expect(dialog).toContainText("hidden by filters");
    else await expect(dialog).not.toContainText(gain.attemptId);
    const cancel = button(page, "Cancel this action");
    await expect(cancel).toBeFocused();
    await stable();
    if (clear) await cancel.click();
    else await page.keyboard.press("Escape");
    await expect(dialog).toHaveCount(0);
    await expect(trigger).toBeFocused();
    await stable();
    await expect(row.getByRole("checkbox")).toBeChecked();
  }
  expect((await download(page, "all")).attempts).toEqual([pitch, gain]);
});

test("outside pointer, body Escape and a second destructive target retire the old preview", async ({
  page,
}) => {
  await page.setViewportSize({ width: 375, height: 812 });
  await open(page, 0);
  await restore(page, 2, 0);
  await open(page, 2);
  const block = page
    .getByRole("article")
    .filter({ hasText: gain.attemptId })
    .getByRole("button", { name: "Delete block" });
  const clear = button(page, "Clear all comparison records");
  const dialog = page.getByRole("dialog");
  await block.click();
  await expect(dialog).toContainText(gain.attemptId);
  await page.mouse.click(2, 10);
  await expect(dialog).toHaveCount(0);
  await expect(block).toBeFocused();
  await block.click();
  const mode = page.getByRole("combobox", { name: "Session mode" });
  await mode.focus();
  await expect(dialog).toHaveCount(0);
  await page.evaluate(() => new Promise((resolve) => requestAnimationFrame(resolve)));
  await expect(mode).toBeFocused();
  await block.click();
  await button(page, "Cancel this action").blur();
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  await expect(block).toBeFocused();
  await block.click();
  await expect(dialog).toContainText(gain.attemptId);
  await clear.click();
  await expect(dialog).toContainText("Local total 2 → 0");
  await expect(button(page, "Confirm delete")).toHaveCount(0);
  await block.click();
  await expect(dialog).toContainText(gain.attemptId);
  await expect(button(page, "Confirm clear all")).toHaveCount(0);
  await page.keyboard.press("Escape");
  await expect(dialog).toHaveCount(0);
  expect((await download(page, "all")).attempts).toEqual([pitch, gain]);
});
