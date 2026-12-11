import { test } from "node:test";
import assert from "node:assert/strict";
import { perimeter } from "../../sut/src/shapes.js";
import { square } from "../../sut/test/helpers.js";
import { rect } from "../support/fixtures/rects.js";

// Driver: hole sut/src/shapes.js:9-11
// Proves: a 2 by 5 rectangle measures 14 around, a 3 square 12
// Oracle: docstring sut/src/shapes.js:8
// Kind: spec
test("the perimeter is twice width plus height", () => {
  assert.equal(perimeter(rect(2, 5)), 14);
  assert.equal(perimeter(square(3)), 12);
});
