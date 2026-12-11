import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

// Driver: stake 1, doc-1
// Proves: the README names the perimeter among the sizes
// Oracle: doc-1
// Kind: spec
test("the README names the perimeter", () => {
  const text = readFileSync(join(process.env.FRAMER_SUT, "README.md"), "utf8");
  assert.match(text, /perimeter/);
});
