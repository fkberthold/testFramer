import assert from "node:assert/strict";
import { test } from "node:test";
import { intersect, union } from "../src/index.ts";

test("union merges two sets", () => {
  assert.deepEqual(
    union(
      [{ start: 1, end: 3 }],
      [
        { start: 2, end: 6 },
        { start: 8, end: 9 },
      ],
    ),
    [
      { start: 1, end: 6 },
      { start: 8, end: 9 },
    ],
  );
});

test("intersect keeps what both sets hold", () => {
  assert.deepEqual(
    intersect(
      [
        { start: 0, end: 5 },
        { start: 8, end: 12 },
      ],
      [{ start: 3, end: 9 }],
    ),
    [
      { start: 3, end: 5 },
      { start: 8, end: 9 },
    ],
  );
});

test("ranges that only touch don't intersect", () => {
  assert.deepEqual(intersect([{ start: 0, end: 2 }], [{ start: 2, end: 4 }]), []);
});
