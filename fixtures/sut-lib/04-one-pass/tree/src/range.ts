/**
 * A half-open range. It holds start and every number below end, so
 * { start: 2, end: 5 } holds 2 and 4.5 but not 5.
 */
export type Range = { readonly start: number; readonly end: number };

function check(r: Range): void {
  if (!Number.isFinite(r.start) || !Number.isFinite(r.end)) {
    throw new TypeError(`range bounds must be finite numbers, got ${r.start} to ${r.end}`);
  }
  if (r.start > r.end) {
    throw new RangeError(`range starts after it ends: ${r.start} to ${r.end}`);
  }
}

/**
 * Write a list of ranges as a normalized set: sorted by start, with no empty
 * ranges and no two ranges that overlap or touch. The argument isn't changed.
 */
export function normalize(ranges: readonly Range[]): Range[] {
  ranges.forEach(check);
  const sorted = ranges
    .filter((r) => r.start < r.end)
    .map((r) => ({ start: r.start, end: r.end }))
    .sort((a, b) => a.start - b.start);
  // Each range is a fresh copy, so growing the last one in place is safe.
  const out: { start: number; end: number }[] = [];
  for (const r of sorted) {
    const last = out.at(-1);
    if (last !== undefined && r.start <= last.end) {
      last.end = r.end;
    } else {
      out.push(r);
    }
  }
  return out;
}

/** True when some range holds x. */
export function contains(ranges: readonly Range[], x: number): boolean {
  ranges.forEach(check);
  return ranges.some((r) => r.start <= x && x < r.end);
}
