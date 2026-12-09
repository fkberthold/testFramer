import { describe, expect, it, vi } from "vitest";
import * as core from "../../src/core.ts";
import { main } from "../../src/cli.ts";
import { handle } from "../../src/web.ts";

vi.mock(import("../../src/core.ts"), async (importOriginal) => {
  const real = await importOriginal();
  return { ...real, split: vi.fn(real.split) };
});

describe("handle", () => {
  it("answers a good query with the shares", () => {
    const reply = handle(new URLSearchParams("total=10.00&people=3"));
    expect(reply).toEqual({ status: 200, body: { shares: ["3.34", "3.33", "3.33"] } });
  });

  it("answers a bad amount with 400", () => {
    expect(handle(new URLSearchParams("total=ten&people=3")).status).toBe(400);
  });

  it("turns a failure inside split into a 400, not a crash", () => {
    vi.mocked(core.split).mockImplementationOnce(() => {
      throw new Error("injected fault");
    });
    const reply = handle(new URLSearchParams("total=10.00&people=3"));
    expect(reply).toEqual({ status: 400, body: { error: "injected fault" } });
  });
});

describe("cli main", () => {
  it("writes usage to err and returns 2 on wrong arguments", () => {
    const err = vi.fn();
    expect(main([], vi.fn(), err)).toBe(2);
    expect(err).toHaveBeenCalledWith("usage: tally <total> <people>");
  });
});
