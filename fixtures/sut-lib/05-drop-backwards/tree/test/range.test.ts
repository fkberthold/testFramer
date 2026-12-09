import assert from "node:assert/strict";
import { test } from "node:test";
import { contains, normalize } from "../src/index.ts";

test("normalize sorts ranges by start", () => {
  assert.deepEqual(
    normalize([
      { start: 5, end: 6 },
      { start: 1, end: 2 },
    ]),
    [
      { start: 1, end: 2 },
      { start: 5, end: 6 },
    ],
  );
});

test("normalize merges ranges that overlap", () => {
  assert.deepEqual(
    normalize([
      { start: 1, end: 4 },
      { start: 3, end: 6 },
    ]),
    [{ start: 1, end: 6 }],
  );
});

test("normalize merges ranges that touch", () => {
  assert.deepEqual(
    normalize([
      { start: 3, end: 5 },
      { start: 1, end: 3 },
    ]),
    [{ start: 1, end: 5 }],
  );
});

test("normalize drops empty ranges", () => {
  assert.deepEqual(
    normalize([
      { start: 2, end: 2 },
      { start: 4, end: 5 },
    ]),
    [{ start: 4, end: 5 }],
  );
});

test("normalize leaves its argument alone", () => {
  const input = [
    { start: 3, end: 4 },
    { start: 1, end: 3 },
  ];
  normalize(input);
  assert.deepEqual(input, [
    { start: 3, end: 4 },
    { start: 1, end: 3 },
  ]);
});

test("normalize drops a range that starts after it ends", () => {
  assert.deepEqual(
    normalize([
      { start: 5, end: 2 },
      { start: 7, end: 8 },
    ]),
    [{ start: 7, end: 8 }],
  );
});

test("normalize throws on a bound that isn't a finite number", () => {
  assert.throws(() => normalize([{ start: 0, end: Number.NaN }]), TypeError);
  assert.throws(() => normalize([{ start: 0, end: Infinity }]), TypeError);
});

test("contains holds start but not end", () => {
  const set = [{ start: 2, end: 5 }];
  assert.equal(contains(set, 2), true);
  assert.equal(contains(set, 4.5), true);
  assert.equal(contains(set, 5), false);
  assert.equal(contains(set, 1.9), false);
});
