import assert from "node:assert/strict";
import { test } from "node:test";
import { intersect, subtract, total, union } from "../src/index.ts";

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

test("subtract cuts holes", () => {
  assert.deepEqual(
    subtract(
      [{ start: 0, end: 10 }],
      [
        { start: 2, end: 3 },
        { start: 5, end: 6 },
      ],
    ),
    [
      { start: 0, end: 2 },
      { start: 3, end: 5 },
      { start: 6, end: 10 },
    ],
  );
});

test("a set minus itself is empty", () => {
  const set = [
    { start: 0, end: 5 },
    { start: 7, end: 8 },
  ];
  assert.deepEqual(subtract(set, set), []);
});

test("total counts overlaps once", () => {
  assert.equal(
    total([
      { start: 0, end: 4 },
      { start: 2, end: 6 },
      { start: 10, end: 11 },
    ]),
    7,
  );
});
