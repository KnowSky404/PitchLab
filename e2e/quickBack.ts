import { expect, type Locator } from "@playwright/test";

// Put the link activation and Back request in the same browser task. Waiting for
// the destination UI to render first would hide a skipped unmount.
export async function quickBack(link: Locator, destination: string, source: string) {
  const paths = await link.evaluate(async (element) => {
    const pop = new Promise<string>((resolve) =>
      window.addEventListener("popstate", () => resolve(location.pathname), { once: true }),
    );
    if (!(element instanceof HTMLAnchorElement)) throw Error("Expected a link");
    element.click();
    const away = location.pathname;
    history.back();
    return [away, await pop];
  });
  expect(paths).toEqual([destination, source]);
}
