import { test, expect, type Page } from "@playwright/test";
import { capture, muteAndObserve } from "./mutedListening";
import { quickBack } from "./quickBack";
const button = (page: Page, name: string) => page.getByRole("button", { name, exact: true });
const begin = (page: Page) => page.getByRole("button", { name: /Start and play/ });
test.beforeEach(async ({ page }) => muteAndObserve(page));

test("an old unlock cannot start tones or enable answers after a stopped block is replaced", async ({
  page,
}) => {
  await page.addInitScript(() => {
    const releases: (() => void)[] = [];
    Object.assign(window, { releases });
    window.AudioContext = class extends AudioContext {
      private held = true;
      override get state(): AudioContextState {
        return this.held ? "suspended" : super.state;
      }
      override async resume() {
        const native = super.resume();
        await new Promise<void>((resolve) =>
          releases.push(() => {
            this.held = false;
            resolve();
          }),
        );
        await native;
      }
    };
  });
  await page.goto("/distance");
  const pending = () =>
    page.evaluate(() => (window as unknown as { releases: (() => void)[] }).releases.length);
  const release = (i: number) =>
    page.evaluate((k) => (window as unknown as { releases: (() => void)[] }).releases[k](), i);
  await begin(page).click();
  await expect.poll(pending).toBe(1);
  await button(page, "Stop practice").click();
  await begin(page).click();
  await expect.poll(pending).toBe(2);
  await release(0);
  await expect(button(page, "First pair")).toBeDisabled();
  expect((await capture(page)).tones).toHaveLength(0);
  await release(1);
  await expect(button(page, "First pair")).toBeEnabled();
  expect((await capture(page)).tones).toHaveLength(4);
  await button(page, "Stop practice").click();
  await expect(page.locator("main")).toContainText("Unanswered · 8");
});

test("immediate Back retires all four voices and requires a new gesture", async ({ page }) => {
  await page.addInitScript(() => {
    const retired = new Set<OscillatorNode>();
    Object.assign(window, { retired });
    const disconnect = OscillatorNode.prototype.disconnect;
    Object.defineProperty(OscillatorNode.prototype, "disconnect", {
      value(this: OscillatorNode, ...args: unknown[]) {
        retired.add(this);
        return Reflect.apply(disconnect, this, args);
      },
    });
  });
  await page.goto("/distance");
  await begin(page).click();
  await expect.poll(async () => (await capture(page)).tones.length).toBe(4);
  await expect(button(page, "First pair")).toBeDisabled();
  await quickBack(page.getByRole("link", { name: "Exit to Home", exact: true }), "/", "/distance");
  await expect(begin(page)).toBeEnabled();
  expect(
    await page.evaluate(() => (window as unknown as { retired: Set<OscillatorNode> }).retired.size),
  ).toBe(4);
  expect((await capture(page)).tones).toHaveLength(4);
  await expect(button(page, "First pair")).toHaveCount(0);
});
