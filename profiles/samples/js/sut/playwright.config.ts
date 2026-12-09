import { defineConfig, devices } from "@playwright/test";

const port = Number(process.env.PORT ?? 3100);

export default defineConfig({
  testDir: "tests/browser",
  use: { baseURL: `http://127.0.0.1:${port}` },
  // Playwright starts the SUT and waits for the URL before the first test.
  webServer: {
    command: "node src/web.ts",
    url: `http://127.0.0.1:${port}`,
    env: { PORT: String(port) },
    reuseExistingServer: false,
  },
  projects: [{ name: "chromium", use: { ...devices["Desktop Chrome"] } }],
});
