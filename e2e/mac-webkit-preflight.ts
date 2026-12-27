import { expect, test } from "@playwright/test";
import { traversalKey } from "./keyboardTraversal";

test("macOS WebKit keyboard traversal evidence", async ({ page, browser }) => {
  expect(process.platform).toBe("darwin");
  expect(browser.browserType().name()).toBe("webkit");
  console.log(
    "Keyboard traversal preflight",
    process.platform,
    browser.browserType().name(),
    browser.version(),
  );

  for (const name of ["chromium", "firefox", "webkit"]) {
    const project = { name, use: { browserName: name }, metadata: {} };
    expect(traversalKey(project, "forward", "linux")).toBe("Tab");
    expect(traversalKey(project, "backward", "linux")).toBe("Shift+Tab");
    expect(traversalKey(project, "forward", "darwin")).toBe("Tab");
    expect(traversalKey(project, "backward", "darwin")).toBe("Shift+Tab");
  }
  const mac = {
    name: "mac-webkit",
    use: { browserName: "webkit" },
    metadata: { keyboardTraversal: "mac-webkit" },
  };
  expect(traversalKey(mac, "forward", "darwin")).toBe("Alt+Tab");
  expect(traversalKey(mac, "backward", "darwin")).toBe("Alt+Shift+Tab");
  expect(() => traversalKey(mac, "forward", "linux")).toThrow();
  expect(() => traversalKey({ ...mac, name: "webkit" }, "forward", "darwin")).toThrow();
  expect(() =>
    traversalKey({ ...mac, use: { browserName: "firefox" } }, "forward", "darwin"),
  ).toThrow();
  expect(() => traversalKey({ ...mac, metadata: {} }, "forward", "darwin")).toThrow();

  await page.setContent(
    '<input id="first"><button id="one">One</button><a id="link" href="#local">Link</a><button id="two">Two</button><input id="last">',
  );
  await page.locator("#first").focus();
  await page.keyboard.press("Tab");
  await expect(page.locator("#last")).toBeFocused();
  await page.locator("#first").focus();
  for (const id of ["one", "link", "two", "last"]) {
    await page.keyboard.press(traversalKey(mac, "forward"));
    await expect(page.locator("#" + id)).toBeFocused();
  }
  for (const id of ["two", "link", "one", "first"]) {
    await page.keyboard.press(traversalKey(mac, "backward"));
    await expect(page.locator("#" + id)).toBeFocused();
  }
  console.log(
    "Keyboard traversal preflight plain Tab skips non-inputs; Option-Tab traverses all controls in both directions.",
  );
});
