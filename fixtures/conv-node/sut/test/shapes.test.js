import { test } from "node:test";
import assert from "node:assert/strict";
import { area } from "../src/shapes.js";
import { square } from "./helpers.js";

test("a 3 by 3 square covers 9", () => {
  assert.equal(area(square(3)), 9);
});
