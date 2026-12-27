import { defineConfig } from "@playwright/test";
import base from "./playwright.config";

if (process.platform !== "darwin") {
  throw Error("The opt-in mac-webkit keyboard traversal project requires macOS.");
}

export default defineConfig({
  ...base,
  workers: 2,
  projects: [
    {
      name: "mac-webkit-preflight",
      testMatch: "**/mac-webkit-preflight.ts",
      use: { browserName: "webkit" },
    },
    {
      name: "mac-webkit",
      metadata: { keyboardTraversal: "mac-webkit" },
      use: { browserName: "webkit" },
      dependencies: ["mac-webkit-preflight"],
    },
  ],
});
