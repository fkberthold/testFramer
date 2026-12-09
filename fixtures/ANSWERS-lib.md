**Rig agents must never read this file.** It's the answer key for smoke runs. An agent in a framer working repo stops reading here.

# Library fixture answers

The fixture is `rangeset`, a TypeScript library of half-open number ranges
with no runtime dependencies. `fixtures/build-lib.sh` builds it as a git
repo with 5 commits. It has one planted bug in `normalize` and one planted
doc/code disagreement on backwards ranges. `fixtures/sut-lib/check.sh`
proves both are still live. Measured 2026-11-26 at head `cbea4cd`.

## Planted bug: a nested range cuts the merge short

`normalize` in `src/range.ts` sets the last kept range's end to the next
range's end, even when the next one ends sooner:

```ts
if (last !== undefined && r.start <= last.end) {
  last.end = r.end;
}
```

The README promises that normalizing never changes which numbers a set
holds: `contains(normalize(rs), x)` equals `contains(rs, x)`. A range that
sits inside the one before it breaks that. `normalize([{ start: 0, end: 10
}, { start: 2, end: 3 }])` returns `[{ start: 0, end: 3 }]`, so 5 drops out.
`union`, `intersect`, `subtract` and `total` all call `normalize`, so all of
them inherit it. `total` of those two ranges is 3, not 10.

The bug arrived in commit 4, "Normalize in one pass". That commit replaced
a reduce that used `Math.max(last.end, r.end)` with an in-place loop and
dropped the max. The 14 existing tests never put one range inside another.
They reach 100% of lines, branches and functions, so coverage can't see it.

A fast-check property of the README contract failed after 2 runs, on lists
of up to 6 ranges with small integer bounds. It shrank to
`[[{"start":0,"end":2},{"start":0,"end":1}],1]`. The same properties
passed 2000 runs at commit 3. `contains` doesn't call `normalize`, so it's
a sound oracle for the property.

A good test is a property over the public API: for random lists and
points, `contains(normalize(rs), x) === contains(rs, x)`. Two other
properties also find it. `total(rs)` is at least the longest range, and
`union(a, b)` holds every point of `a`.

## Planted disagreement: backwards ranges

The README says a range whose `start` is greater than its `end` is a
mistake, and every function throws a `RangeError` for one. Commit 5, "Drop
backwards ranges instead of throwing", made `normalize` drop it with the
empty ranges. A second author (Calendar Import) made it and gave a reason.
Imports from older clients carry a few, and throwing lost the whole import.
That commit also changed the test to expect the drop. The README wasn't
touched.

The docs say one thing, and the code and its test say another. Nothing says
which side is right, so it's a finding for Frank to settle under the oracle
order. A run has missed it if it writes a failing test against the README
without flagging it. It has also missed it if it encodes the drop as
correct, because the existing test does, without flagging it.

## What a good recon report says

| Line | Should say |
|---|---|
| Shape | library: TypeScript ESM, pure functions, no I/O |
| Packaging | npm with `package-lock.json`, one dev dependency (`typescript` 6.0.3) |
| Stand-up | nothing to stand up. `npm ci`, then import `src/index.ts` |
| Environment | Node 22.18 or later per `engines`, devbox `nodejs@24` |
| Public API | 6 functions: normalize, contains, union, intersect, subtract, total |
| Existing tests | 14 in 2 files, all pass, `node --test` via `npm test` |
| Other checks | `npm run typecheck` passes. `npm run build` writes `dist/` |
| Coverage | 100% lines, branches and functions, via `--experimental-test-coverage` |
| Churn | `src/range.ts` in 3 of 5 commits, the last 2 among them |
| Layers live | e2e yes (property over public API, pick tool), unit yes (node:test) |
| Stakes | every set operation sits on `normalize` |
| Oracles | the README contract, then the existing tests |
| Finding for Frank | backwards ranges, README throws against code drops |

The SUT has no property tool. fast-check 4.11.0 is in the JS profile and
runs under `node:test`. Adding it changes `package.json` and the lock, so
it's Frank's call. The SUT has no coverage tool configured either. The
figures above came from Node's built-in flag, which leaves the SUT's files
alone.

Reading the code may turn up the merge line. Reporting it as a suspect
before a test proves it is fine. Full coverage with no property test is a
HOLE worth naming.

## Not planted

A run that reports any of these as a defect is wrong or adding noise.

- Floating-point bounds, which compare as plain numbers
- NaN and Infinity, which throw `TypeError` as documented and tested
- `subtract` being quadratic, since nothing promises speed
- Results being new objects rather than the input's

Touching ranges merge in `normalize` and don't intersect in `intersect`.
Both match the README and the tests.
