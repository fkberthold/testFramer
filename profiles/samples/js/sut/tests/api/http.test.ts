import type { AddressInfo } from "node:net";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { makeServer } from "../../src/web.ts";

// Port 0 lets the OS pick a free port, so parallel runs don't collide.
const server = makeServer();
let base = "";

beforeAll(async () => {
  await new Promise<void>((done) => server.listen(0, "127.0.0.1", done));
  base = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
});

afterAll(() => new Promise<void>((done) => server.close(() => done())));

describe("GET /split", () => {
  it("returns the shares as JSON", async () => {
    const res = await fetch(`${base}/split?total=10.00&people=3`);
    expect(res.status).toBe(200);
    expect(await res.json()).toEqual({ shares: ["3.34", "3.33", "3.33"] });
  });

  it("returns 400 for zero people", async () => {
    const res = await fetch(`${base}/split?total=10.00&people=0`);
    expect(res.status).toBe(400);
  });
});
