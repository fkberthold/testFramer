// Property tests with fast-check. Uses globals, like core.test.ts.
import fc from "fast-check";
import { formatAmount, parseAmount, split } from "../../src/core.ts";

const cents = fc.integer({ min: 0, max: 10_000_000 });
const people = fc.integer({ min: 1, max: 50 });

describe("split properties", () => {
  it("adds up to the total, with shares one cent apart at most", () => {
    fc.assert(
      fc.property(cents, people, (total, n) => {
        const shares = split(total, n);
        expect(shares.reduce((a, b) => a + b, 0)).toBe(total);
        expect(Math.max(...shares) - Math.min(...shares)).toBeLessThanOrEqual(1);
      }),
    );
  });

  it("round-trips through formatAmount and parseAmount", () => {
    fc.assert(fc.property(cents, (c) => parseAmount(formatAmount(c)) === c));
  });
});
