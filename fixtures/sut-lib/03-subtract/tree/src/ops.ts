import { normalize, type Range } from "./range.ts";

/** The numbers in a or b. */
export function union(a: readonly Range[], b: readonly Range[]): Range[] {
  return normalize([...a, ...b]);
}

/** The numbers in both a and b. */
export function intersect(a: readonly Range[], b: readonly Range[]): Range[] {
  const x = normalize(a);
  const y = normalize(b);
  const out: Range[] = [];
  let i = 0;
  let j = 0;
  while (i < x.length && j < y.length) {
    const start = Math.max(x[i].start, y[j].start);
    const end = Math.min(x[i].end, y[j].end);
    if (start < end) out.push({ start, end });
    // Step past whichever range ends first. The other may reach the next one.
    if (x[i].end < y[j].end) i++;
    else j++;
  }
  return out;
}

/** The numbers in a that aren't in b. */
export function subtract(a: readonly Range[], b: readonly Range[]): Range[] {
  const cuts = normalize(b);
  const out: Range[] = [];
  for (const r of normalize(a)) {
    let start = r.start;
    for (const cut of cuts) {
      if (cut.end <= start || cut.start >= r.end) continue;
      if (cut.start > start) out.push({ start, end: cut.start });
      start = cut.end;
    }
    if (start < r.end) out.push({ start, end: r.end });
  }
  return out;
}

/** The summed length of the ranges, with overlaps counted once. */
export function total(ranges: readonly Range[]): number {
  return normalize(ranges).reduce((sum, r) => sum + (r.end - r.start), 0);
}
