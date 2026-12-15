import { expect, test } from "@playwright/test";
import { readFileSync } from "node:fs";

const fixture = readFileSync("shared/test-vectors/direction-exchange-v1.txt", "utf8").trimEnd();
const file = "pitchlab-direction.json";

test("Settings exchanges exact Web trials and Apple scores across two synthetic providers", async ({
  page,
}) => {
  const headers = {
    "access-control-allow-origin": "*",
    "access-control-expose-headers": "ETag",
    etag: '"1"',
  };
  const mockGist = {
    id: "abcde",
    owner: { id: 42 },
    public: false,
    files: { [file]: { filename: file, content: fixture, truncated: false } },
  };
  let saved = "",
    writes = 0;
  await page.route("https://**/*", async (route) => {
    const r = route.request();
    if (r.url() === "https://api.github.com/user" && r.method() === "GET")
      return route.fulfill({ json: { id: 42 }, headers });
    if (r.url() === "https://api.github.com/gists/abcde" && r.method() === "GET")
      return route.fulfill({ json: mockGist, headers });
    if (r.url() !== `https://dav.example.invalid/${file}`) return route.abort();
    if (r.method() === "PUT") {
      expect(r.headers()["if-none-match"]).toBe("*");
      saved = r.postData() ?? "";
      writes++;
      return route.fulfill({ status: 201, headers, body: "" });
    }
    expect(r.method()).toBe("GET");
    return route.fulfill({
      headers,
      status: saved ? 200 : 404,
      body: saved,
      contentType: "application/json",
    });
  });
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/settings");
  await page.getByLabel("与 Apple 交换音高辨别记录").check();
  await page.getByLabel("Gist ID").fill("abcde");
  const token = page.getByLabel("GitHub token");
  const preview = page.getByRole("button", { name: "预览下载" });
  let cancel = true;
  const prompts: string[] = [];
  page.on("dialog", async (d) => {
    prompts.push(d.message());
    if (cancel && d.message().includes("确认下载音高辨别记录")) await d.dismiss();
    else await d.accept();
  });
  await token.fill("synthetic");
  await preview.click();
  await expect(token).toHaveValue("");
  expect(prompts[1]).toContain("0 / 2 / 2");
  cancel = false;
  await token.fill("synthetic");
  await preview.click();
  await expect(page.locator("output")).toContainText("已保存");
  await token.fill("synthetic");
  await preview.click();
  await expect(page.locator("output")).toContainText("没有待添加");
  await page.getByRole("combobox", { name: "服务" }).selectOption("dav");
  await page.getByLabel("WebDAV URL").fill("https://dav.example.invalid/");
  await page.getByLabel("用户名").fill("fixture");
  await page.getByLabel("应用密码").fill("synthetic");
  await page.getByRole("button", { name: "预览上传" }).click();
  await expect(page.locator("output")).toContainText("已回读核对");
  expect(saved).toBe(fixture);
  expect(writes).toBe(1);
  await page.goto("/history");
  await expect(page.getByText("Apple · 仅成绩摘要")).toBeVisible();
  await expect(page.getByText("Web · 含逐题记录")).toBeVisible();
  await expect(page.getByText("8 / 10", { exact: true })).toBeVisible();
  await expect(page.getByText("6 / 10", { exact: true })).toBeVisible();
  expect(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth)).toBe(true);
});
