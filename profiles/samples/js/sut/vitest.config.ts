import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    // Globals let Jest run the unit tests unchanged.
    globals: true,
    include: ["tests/{unit,component,api,e2e}/**/*.test.ts"],
    coverage: {
      provider: "v8",
      include: ["src/**/*.ts"],
    },
  },
});
