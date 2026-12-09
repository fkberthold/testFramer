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
  return ranges
    .filter((r) => r.start < r.end)
    .sort((a, b) => a.start - b.start)
    .reduce<Range[]>((out, r) => {
      const last = out.at(-1);
      if (last !== undefined && r.start <= last.end) {
        return [...out.slice(0, -1), { start: last.start, end: Math.max(last.end, r.end) }];
      }
      return [...out, { start: r.start, end: r.end }];
    }, []);
}

/** True when some range holds x. */
export function contains(ranges: readonly Range[], x: number): boolean {
  ranges.forEach(check);
  return ranges.some((r) => r.start <= x && x < r.end);
}
