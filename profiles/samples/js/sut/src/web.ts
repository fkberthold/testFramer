// HTTP API: GET /split?total=10.00&people=3 returns the shares as JSON.
// GET / serves a form that calls the API, for browser tests.

import { createServer, type Server } from "node:http";
import { pathToFileURL } from "node:url";
import { formatAmount, parseAmount, split } from "./core.ts";

export type Reply = { status: number; body: Record<string, unknown> };

// Answer a /split query string with a status code and a JSON body.
export function handle(query: URLSearchParams): Reply {
  try {
    const total = parseAmount(query.get("total") ?? "");
    const shares = split(total, Number(query.get("people")));
    return { status: 200, body: { shares: shares.map(formatAmount) } };
  } catch (e) {
    return { status: 400, body: { error: (e as Error).message } };
  }
}

const PAGE = `<!doctype html>
<title>tally</title>
<form id="f">
  <label>Total <input name="total" value="10.00"></label>
  <label>People <input name="people" value="3"></label>
  <button>Split</button>
</form>
<output id="shares"></output>
<script>
  document.getElementById("f").addEventListener("submit", async (ev) => {
    ev.preventDefault();
    const q = new URLSearchParams(new FormData(ev.target));
    const body = await (await fetch("/split?" + q)).json();
    document.getElementById("shares").textContent = body.shares ? body.shares.join(" ") : body.error;
  });
</script>`;

export function makeServer(): Server {
  return createServer((req, res) => {
    const url = new URL(req.url ?? "/", "http://localhost");
    if (url.pathname === "/") {
      res.writeHead(200, { "content-type": "text/html" }).end(PAGE);
      return;
    }
    const reply = url.pathname === "/split" ? handle(url.searchParams) : { status: 404, body: { error: "not found" } };
    res.writeHead(reply.status, { "content-type": "application/json" }).end(JSON.stringify(reply.body));
  });
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const port = Number(process.env.PORT ?? 3000);
  makeServer().listen(port, "127.0.0.1", () => console.log(`listening on ${port}`));
}
