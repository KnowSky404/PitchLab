import { type Page, test } from "@playwright/test";

type Direction = "forward" | "backward";
type TraversalProject = {
  name: string;
  metadata: Record<string, unknown>;
  use: { browserName?: string };
};

export function traversalKey(
  project: TraversalProject,
  direction: Direction,
  platform = process.platform,
): string {
  const mode = project.metadata.keyboardTraversal;
  if (mode === undefined && project.name !== "mac-webkit") {
    return direction === "forward" ? "Tab" : "Shift+Tab";
  }
  if (
    platform !== "darwin" ||
    project.name !== "mac-webkit" ||
    project.use.browserName !== "webkit" ||
    mode !== "mac-webkit"
  ) {
    throw Error(
      "The alternate keyboard traversal requires the explicit mac-webkit project on macOS.",
    );
  }
  return direction === "forward" ? "Alt+Tab" : "Alt+Shift+Tab";
}

export async function traverse(page: Page, direction: Direction = "forward") {
  await page.keyboard.press(traversalKey(test.info().project, direction));
}
