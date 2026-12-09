import { expect, test } from "@playwright/test";

test("the form shows the shares", async ({ page }) => {
  await page.goto("/");
  await page.getByLabel("People").fill("4");
  await page.getByRole("button", { name: "Split" }).click();
  await expect(page.locator("#shares")).toHaveText("2.50 2.50 2.50 2.50");
});
