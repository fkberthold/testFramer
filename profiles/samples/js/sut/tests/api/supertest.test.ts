import request from "supertest";
import { describe, it } from "vitest";
import { makeServer } from "../../src/web.ts";

// supertest binds the server to a free port for each request.
describe("GET /split through supertest", () => {
  it("returns the shares as JSON", async () => {
    await request(makeServer())
      .get("/split?total=10.00&people=3")
      .expect(200, { shares: ["3.34", "3.33", "3.33"] });
  });
});
