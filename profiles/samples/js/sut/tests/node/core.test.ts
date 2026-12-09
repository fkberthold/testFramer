// Node's built-in runner, with no packages installed. Node 24 strips the
// types, so imports name the .ts file.
import assert from "node:assert/strict";
import { describe, it } from "node:test";
import { parseAmount, split } from "../../src/core.ts";

describe("core under node:test", () => {
  it("reads dollars and cents", () => {
    assert.equal(parseAmount("10.05"), 1005);
  });

  it("gives the odd cents to the first shares", () => {
    assert.deepEqual(split(1000, 3), [334, 333, 333]);
  });
});
