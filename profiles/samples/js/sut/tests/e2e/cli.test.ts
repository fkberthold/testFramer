import { spawnSync } from "node:child_process";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "vitest";

const cli = fileURLToPath(new URL("../../src/cli.ts", import.meta.url));

// Runs the CLI as its own node process, the way a user would.
function tally(...args: string[]) {
  return spawnSync(process.execPath, [cli, ...args], { encoding: "utf8" });
}

describe("tally CLI", () => {
  it("prints each share", () => {
    const run = tally("10.00", "3");
    expect(run.status).toBe(0);
    expect(run.stdout.trim()).toBe("3.34 3.33 3.33");
  });

  it("exits 2 on a bad amount", () => {
    const run = tally("ten", "3");
    expect(run.status).toBe(2);
    expect(run.stderr).toContain("not an amount");
  });
});
