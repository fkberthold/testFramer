# rangeset

Sets of half-open number ranges, for TypeScript and JavaScript. No runtime
dependencies.

```ts
import { normalize, subtract, total } from "rangeset";

const busy = normalize([{ start: 9, end: 12 }, { start: 11, end: 13 }]);
// [{ start: 9, end: 13 }]
const free = subtract([{ start: 8, end: 18 }], busy);
// [{ start: 8, end: 9 }, { start: 13, end: 18 }]
total(free); // 6
```

## Ranges

A range is `{ start, end }` with finite numbers. It holds `start` and every
number below `end`, so `{ start: 2, end: 5 }` holds 2 and 4.5 but not 5. A
range whose `start` equals its `end` is empty.

A range whose `start` is greater than its `end` is a mistake, and every
function throws a `RangeError` for one. A bound that isn't a finite number
throws a `TypeError`.

## Contract

Every function that returns ranges returns a normalized set:

- sorted by `start`
- no empty ranges
- no two ranges overlap or touch

Normalizing never changes which numbers a set holds. For any list `rs` and
number `x`, `contains(normalize(rs), x)` equals `contains(rs, x)`.

Every function takes any list of ranges, normalized or not, and leaves its
arguments alone.

## API

| Function | Returns |
|---|---|
| `normalize(ranges)` | the same numbers as a normalized set |
| `contains(ranges, x)` | `true` when some range holds `x` |
| `union(a, b)` | the numbers in `a` or `b` |
| `intersect(a, b)` | the numbers in both `a` and `b` |
| `subtract(a, b)` | the numbers in `a` that aren't in `b` |
| `total(ranges)` | the summed length, with overlaps counted once |

## Develop

Node 22.18 or later runs the TypeScript sources and tests without a build.

```sh
npm ci
npm test
npm run typecheck
npm run build    # writes dist/
```
