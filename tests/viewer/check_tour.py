"""Walk an export's guided tour in headless Chrome (testFramer-9hl).

usage: check_tour.py <export dir> [<shot dir>]

It serves <export dir> on a free local port and opens its report page. At
1920, 1280 and 390 px wide, the page's side nav must sit beside a main
wider than 46rem, or in a row above it on the phone, hold the start button,
and mark a section once its link is followed. Paragraphs keep a readable
measure. Then it walks every stop four ways: with the Next button on a 1920 and a 1280 px
screen, with the arrow keys, and with Next on a 390 px phone screen. At each
stop the card must show "Stop k of N", find its anchor (the ring shows),
hold focus on its title, sit inside the screen, and keep the page's CSS out.
The card stays on the screen when the page scrolls to its top or bottom.
Then the Back button, the browser's Back and the left arrow each step back,
a reload keeps the stop, Esc closes the tour and the
start button returns. Any console error, page error or CSP refusal fails.
It saves a screenshot of each stop to <shot dir> when given, prints the
results as JSON and exits 1 when a check failed. Set CHROME to a browser
binary when Playwright's own build won't start.
"""
import functools
import http.server
import json
import os
import socket
import sys
import threading
import time

from playwright.sync_api import sync_playwright

STATE = """() => {
  const h = document.querySelector("[data-framer-tour]");
  if (!h) return null;
  const r = h.shadowRoot, c = r.querySelector(".card"), t = r.querySelector("h2");
  const b = c.getBoundingClientRect();
  // The report page's nav holds the start button. The viewer has the floating one.
  const slot = document.querySelector("[data-tour-start]");
  const inNav = !!(slot && !slot.hidden && slot.querySelector("button"));
  return {hidden: c.hidden, count: r.querySelector(".count").textContent, title: t.textContent,
          ring: !r.querySelector(".ring").hidden, start: inNav || !r.querySelector(".start").hidden, inNav: inNav,
          focus: document.activeElement === h && r.activeElement === t,
          border: getComputedStyle(t).borderTopWidth,
          card: [b.left, b.top, b.right, b.bottom], vw: innerWidth, vh: innerHeight,
          url: location.pathname + location.search + location.hash};
}"""


def serve(root):
    s = socket.socket()
    s.bind(("127.0.0.1", 0))
    port = s.getsockname()[1]
    s.close()
    class Quiet(http.server.SimpleHTTPRequestHandler):
        def log_message(self, *a):
            pass
    handler = functools.partial(Quiet, directory=root)
    httpd = http.server.ThreadingHTTPServer(("127.0.0.1", port), handler)
    threading.Thread(target=httpd.serve_forever, daemon=True).start()
    return httpd, "http://127.0.0.1:%d/" % port


def main():
    root, shots = sys.argv[1], (sys.argv[2] if len(sys.argv) > 2 else None)
    if shots:
        os.makedirs(shots, exist_ok=True)
    httpd, base = serve(root)
    failures, stops, errors, missing, layouts = [], [], [], [], []

    def fail(msg):
        failures.append(msg)

    with sync_playwright() as pw:
        exe = os.environ.get("CHROME")
        browser = pw.chromium.launch(**({"executable_path": exe} if exe else {}))

        def new_page(width, height):
            page = browser.new_page(viewport={"width": width, "height": height})
            # A missing optional file the viewer fetches (picks.md) logs a 404, which the response check names.
            page.on("console", lambda m: m.type == "error" and not m.text.startswith("Failed to load resource")
                    and errors.append("console: " + m.text))
            page.on("pageerror", lambda e: errors.append("pageerror: %s" % e))
            page.on("response", lambda r: r.status >= 400 and missing.append(r.url[len(base) - 1:]))
            return page

        def state(page):
            try:
                return page.evaluate(STATE)
            except Exception:  # a navigation is under way
                return None

        def wait_stop(page, k, n, label):
            want, t0, s = "Stop %d of %d" % (k, n), time.time(), None
            while time.time() - t0 < 8:
                s = state(page)
                if s and not s["hidden"] and s["count"] == want and s["ring"]:
                    break
                time.sleep(0.1)
            time.sleep(0.45)
            s = state(page) or {}
            rec = {"pass": label, "stop": k, "title": s.get("title"), "url": s.get("url"), "ring": s.get("ring"),
                   "focus": s.get("focus"), "card": s.get("card")}
            if s.get("count") != want:
                fail("%s: stop %d shows %r" % (label, k, s.get("count")))
            if not s.get("ring"):
                fail("%s: stop %d (%s) never found its anchor" % (label, k, s.get("title")))
            if not s.get("focus"):
                fail("%s: stop %d lost focus from the card" % (label, k))
            if s.get("border") not in ("0px", None):
                fail("%s: stop %d's title has the page's border %s" % (label, k, s.get("border")))
            c = s.get("card") or [0, 0, 0, 0]
            if c[0] < 0 or c[1] < 0 or c[2] > s.get("vw", 0) + 1 or c[3] > s.get("vh", 0) + 1:
                fail("%s: stop %d's card %s leaves the %sx%s screen" % (label, k, c, s.get("vw"), s.get("vh")))
            if shots:
                page.screenshot(path=os.path.join(shots, "%s-%02d.png" % (label, k)))
            stops.append(rec)
            # The reader scrolls the anchor away, or the browser jumps to a hash after load: the card stays on screen.
            for where in ("0", "document.documentElement.scrollHeight"):
                page.evaluate("() => window.scrollTo(0, %s)" % where)
                time.sleep(0.15)
                t = state(page) or {}
                c = t.get("card") or [0, 0, 0, 0]
                if c[0] < 0 or c[1] < 0 or c[2] > t.get("vw", 0) + 1 or c[3] > t.get("vh", 0) + 1:
                    fail("%s: stop %d's card %s leaves the screen after a scroll" % (label, k, c))
            return s

        def card_click(page, name):
            page.evaluate("n => (n === 'start' && document.querySelector('[data-tour-start] button') || "
                          "document.querySelector('[data-framer-tour]').shadowRoot.querySelector('button.' + n))"
                          ".click()", name)

        def report_layout(page, width):
            """The side nav beside a wide main, or a row above it on a narrow screen, with the start button in it."""
            page.goto(base + "index.html")
            page.wait_for_load_state("load")
            s = state(page)
            if not s or not s["inNav"] or not s["hidden"]:
                fail("report page at %d px: no start button in the nav, or a card with no ?tour" % width)
            g = page.evaluate("""() => {
              const m = document.querySelector("main").getBoundingClientRect();
              const n = document.querySelector("nav.toc").getBoundingClientRect();
              const p = document.querySelector("main p.lede").getBoundingClientRect();
              return {main: m.width, mainLeft: m.left, mainTop: m.top, navRight: n.right, navBottom: n.bottom,
                      lede: p.width, em: parseFloat(getComputedStyle(document.body).fontSize)};
            }""")
            if width >= 1000 and not (g["navRight"] <= g["mainLeft"] and g["main"] >= 50 * g["em"]):
                fail("report page at %d px: the nav isn't beside a main wider than 46rem: %s" % (width, g))
            if width < 900 and not g["navBottom"] <= g["mainTop"] + 1:
                fail("report page at %d px: the nav isn't a row above the page: %s" % (width, g))
            if g["lede"] > 75 * g["em"]:
                fail("report page at %d px: a paragraph runs %d px, past a readable measure" % (width, g["lede"]))
            if shots:
                page.screenshot(path=os.path.join(shots, "start-%d.png" % width))
            # A nav link marks its section once the page is there.
            page.evaluate("() => document.querySelector(\"nav.toc a[href='#bugs-found']\").click()")
            time.sleep(0.3)
            cur = page.evaluate("() => document.querySelector(\"nav.toc a[href='#bugs-found']\").getAttribute('aria-current')")
            if cur != "location":
                fail("report page at %d px: the nav didn't mark Bugs found after its link: %r" % (width, cur))
            layouts.append(dict(g, width=width, current=cur))

        # Desktop, by the Next button, from the start button in the nav, on a wide and a laptop screen.
        n = 0
        for width, label in ((1920, "wide"), (1280, "click")):
            page = new_page(width, 1080 if width > 1600 else 900)
            report_layout(page, width)
            page.goto(base + "index.html")
            page.wait_for_load_state("load")
            n = page.evaluate("() => window.FRAMER_TOUR.steps.length")
            card_click(page, "start")
            for k in range(1, n + 1):
                wait_stop(page, k, n, label)
                if k < n:
                    card_click(page, "next")
            if label == "wide":
                page.close()
        # Back steps one stop, and a reload keeps it.
        card_click(page, "back")
        wait_stop(page, n - 1, n, "back")
        page.reload()
        wait_stop(page, n - 1, n, "reload")
        card_click(page, "close")
        time.sleep(0.2)
        s = state(page) or {}
        if not s.get("hidden") or not s.get("start") or "tour=" in s.get("url", ""):
            fail("close: the card stayed, the start button didn't come back or ?tour stayed: %s" % s.get("url"))
        page.close()

        # The keyboard: arrows step, Esc closes.
        page = new_page(1280, 900)
        page.goto(base + "index.html?tour=1")
        for k in range(1, n + 1):
            wait_stop(page, k, n, "keys")
            if k < n:
                page.keyboard.press("ArrowRight")
        # The browser's Back steps back one stop, on one page or across two.
        page.go_back()
        wait_stop(page, n - 1, n, "history-back")
        page.keyboard.press("ArrowLeft")
        wait_stop(page, n - 2, n, "keys-back")
        page.keyboard.press("Escape")
        time.sleep(0.2)
        s = state(page) or {}
        if not s.get("hidden") or not s.get("start") or "tour=" in s.get("url", ""):
            fail("Esc: the tour didn't close: %s" % s.get("url"))
        page.close()

        # A phone-sized screen.
        page = new_page(390, 844)
        report_layout(page, 390)
        page.goto(base + "index.html?tour=1")
        for k in range(1, n + 1):
            wait_stop(page, k, n, "phone")
            if k < n:
                card_click(page, "next")
        page.close()
        browser.close()
    httpd.shutdown()
    for e in errors:
        fail(e)
    missing = sorted(set(missing))
    for m in missing:
        if m.startswith("/tour/") or m.split("?")[0].endswith((".js", ".css")):
            fail("missing: " + m)
    print(json.dumps({"layouts": layouts, "stops": stops, "errors": errors, "missing": missing, "failures": failures},
                     indent=1))
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
