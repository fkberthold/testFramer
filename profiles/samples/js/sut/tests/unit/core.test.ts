// Uses the runner's globals, so Vitest and Jest both run this file.
import { formatAmount, parseAmount, split } from "../../src/core.ts";

describe("parseAmount", () => {
  it.each([
    ["10", 1000],
    ["10.5", 1050],
    ["10.05", 1005],
    ["0.01", 1],
  ])("reads %s as %i cents", (text, cents) => {
    expect(parseAmount(text)).toBe(cents);
  });

  it.each(["", "abc", "1.234", "-1.00"])("rejects %j", (text) => {
    expect(() => parseAmount(text)).toThrow(RangeError);
  });
});

describe("formatAmount", () => {
  it("pads the cents", () => {
    expect(formatAmount(1005)).toBe("10.05");
  });
});

describe("split", () => {
  it("gives the odd cents to the first shares", () => {
    expect(split(1000, 3)).toEqual([334, 333, 333]);
  });

  it.each([0, 1.5])("rejects %d people", (people) => {
    expect(() => split(1000, people)).toThrow(RangeError);
  });
});
