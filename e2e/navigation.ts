import type { Page } from "@playwright/test";

export const openTrain = (page: Page) => page.locator('nav a[href="/train"]').click();
