import { defineConfig } from "@playwright/test";
const baseURL = "http://127.0.0.1:4173";
export default defineConfig({
  testDir: "e2e",
  timeout: 90000,
  expect: { timeout: 8000 },
  workers: 3,
  reporter: "list",
  use: { baseURL, trace: "retain-on-failure", actionTimeout: 10000, locale: "zh-CN" },
  projects: (["chromium", "firefox", "webkit"] as const).map((browserName) => ({
    name: browserName,
    use: { browserName },
  })),
  webServer: {
    command:
      "bun run build && bun x wrangler dev --local --ip 127.0.0.1 --port 4173 --show-interactive-dev-session=false",
    url: baseURL,
    timeout: 90000,
  },
});
