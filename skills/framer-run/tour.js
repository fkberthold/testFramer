// The export's guided tour (testFramer-9hl). export.py copies this file to
// tour/tour.js and writes tour/steps.js beside it, which sets
// window.FRAMER_TOUR from layouts/TOUR.json and the run's facts. Both the
// report page and the viewer load the two files. With JS off, both pages
// read in full and there's no tour.
//
// The stop lives in the URL as ?tour=N, so a reload, Back or a pasted link
// keeps it. A move on one page pushes a history entry, so Back steps back a
// stop. The viewer owns the hash, so the tour sets the hash once per
// stop and then waits up to 5 s for the stop's anchor: [data-block] on the
// report page, [data-tour] in the viewer. If the anchor never shows, the
// card sits at the bottom with its text and no ring. The card and ring live
// in a shadow root, so the page's CSS can't reach them. Step text goes in as
// text, never HTML.
(function () {
  "use strict";
  var T = window.FRAMER_TOUR;
  var me = document.currentScript;
  if (!T || !T.steps || !T.steps.length || !T.pages || !me) return;
  var ROOT = new URL("..", me.src);
  var WAIT_MS = 5000, POLL_MS = 100, NARROW = 600;

  function pageUrl(kind) { return new URL(T.pages[kind], ROOT); }
  function bare(p) { return p.replace(/index\.html$/, ""); }
  var HERE = bare(location.pathname) === bare(pageUrl("viewer").pathname) ? "viewer" : "report";

  function stopNo() {
    var n = parseInt(new URLSearchParams(location.search).get("tour"), 10);
    return n >= 1 && n <= T.steps.length ? n : 0;
  }
  function hashNow() {
    var h = location.hash.replace(/^#/, "");
    try { return decodeURIComponent(h); } catch (e) { return h; }
  }
  // The viewer may rewrite a route as it draws, so a longer hash still counts.
  function onRoute(route) {
    var h = hashNow();
    return h === route || h.indexOf(route + "/") === 0;
  }
  function withStop(n, hash) {
    var u = new URL(location.href);
    if (n) u.searchParams.set("tour", String(n)); else u.searchParams.delete("tour");
    u.hash = hash === undefined ? location.hash : hash;
    return u.pathname + u.search + u.hash;
  }

  // ---- the card, the ring and the start button, in a shadow root ----
  var host = document.createElement("div");
  host.setAttribute("data-framer-tour", "");
  var root = host.attachShadow({ mode: "open" });
  var style = document.createElement("style");
  style.textContent = [
    ":host{all:initial}",
    "*{box-sizing:border-box}",
    ".ring{position:fixed;z-index:2147483646;pointer-events:none;border-radius:6px;",
    "box-shadow:0 0 0 3px #0969da,0 0 0 9999px rgba(0,0,0,.22);transition:all .15s}",
    ".card{position:fixed;z-index:2147483647;width:min(24rem,calc(100vw - 1rem));max-height:70vh;overflow:auto;",
    "background:#fff;color:#1b1f24;border:1px solid #d0d7de;border-radius:8px;padding:.85rem 1rem .75rem;",
    "box-shadow:0 8px 24px rgba(0,0,0,.25);font:15px/1.5 system-ui,-apple-system,'Segoe UI',Roboto,sans-serif}",
    ".card.narrow{left:.5rem!important;right:.5rem;bottom:.5rem;top:auto!important;width:auto;max-height:45vh}",
    ".count{font-size:.8rem;color:#57606a;margin:0 0 .2rem}",
    "h2{all:unset;display:block;font-weight:650;font-size:1.05rem;line-height:1.3;margin:0 0 .4rem;outline:none}",
    // Focus sits on the title so a screen reader reads the stop. The buttons show focus, the title needn't.
    "h2:focus,h2:focus-visible{outline:none}",
    "p.text{margin:0 0 .75rem;overflow-wrap:anywhere}",
    ".row{display:flex;gap:.5rem;align-items:center}",
    ".row .gap{flex:1}",
    "button{font:inherit;font-size:.9rem;padding:.3rem .8rem;border-radius:6px;border:1px solid #d0d7de;",
    "background:#f6f8fa;color:inherit;cursor:pointer}",
    "button.next{background:#0969da;border-color:#0969da;color:#fff}",
    "button:disabled{opacity:.45;cursor:default}",
    "button:focus-visible{outline:2px solid #0969da;outline-offset:2px}",
    ".close{border:none;background:none;font-size:1.2rem;line-height:1;padding:.1rem .4rem;position:absolute;top:.4rem;right:.4rem}",
    ".start{position:fixed;z-index:2147483647;right:1rem;bottom:1rem;background:#0969da;border-color:#0969da;color:#fff;",
    "box-shadow:0 4px 12px rgba(0,0,0,.25)}",
    "@media (prefers-color-scheme:dark){.card{background:#161b22;color:#e6edf3;border-color:#30363d}",
    ".count{color:#9da7b3}button{background:#21262d;border-color:#30363d}",
    "button.next,.start{background:#1f6feb;border-color:#1f6feb}.ring{box-shadow:0 0 0 3px #58a6ff,0 0 0 9999px rgba(0,0,0,.35)}}",
    "@media (forced-colors:active){.ring{box-shadow:none;outline:3px solid Highlight}}",
    "@media print{.card,.ring,.start{display:none}}"
  ].join("");
  root.appendChild(style);

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  var ring = el("div", "ring");
  ring.hidden = true;
  var card = el("div", "card");
  card.setAttribute("role", "dialog");
  card.setAttribute("aria-modal", "false");
  card.setAttribute("aria-labelledby", "tour-title");
  card.setAttribute("aria-describedby", "tour-text");
  card.hidden = true;
  var count = el("p", "count");
  var title = el("h2");
  title.id = "tour-title";
  title.tabIndex = -1;
  var text = el("p", "text");
  text.id = "tour-text";
  var back = el("button", "back", "Back");
  var next = el("button", "next", "Next");
  var close = el("button", "close", "\u00d7");
  close.setAttribute("aria-label", "Close the tour");
  [back, next, close].forEach(function (b) { b.type = "button"; });
  var row = el("div", "row");
  row.appendChild(back);
  row.appendChild(el("span", "gap"));
  row.appendChild(next);
  card.appendChild(close);
  card.appendChild(count);
  card.appendChild(title);
  card.appendChild(text);
  card.appendChild(row);
  var start = el("button", "start", T.start || "Take the tour");
  start.type = "button";
  start.hidden = true;
  root.appendChild(ring);
  root.appendChild(card);
  root.appendChild(start);
  // The report page's side nav has a slot for the start button, so it sits in
  // the nav, styled by the page. A page with no slot gets the floating one.
  var slot = document.querySelector("[data-tour-start]");
  var navStart = null;
  if (slot) {
    navStart = document.createElement("button");
    navStart.type = "button";
    navStart.textContent = T.start || "Take the tour";
    slot.appendChild(navStart);
    slot.hidden = false;
  }
  function showStart(on) { start.hidden = !on || !!navStart; }

  // ---- placing the card beside its anchor ----
  var current = 0, target = null, token = 0;

  function find(anchor) {
    var m = /^(report|viewer):(.+)$/.exec(anchor || "");
    if (!m) return null;
    var attr = m[1] === "report" ? "data-block" : "data-tour";
    var e = document.querySelector("[" + attr + '="' + m[2].replace(/["\\]/g, "\\$&") + '"]');
    return e && e.getClientRects().length ? e : null;
  }
  // A bar stuck across the top of the screen: the viewer's header, or the report page's nav on a phone.
  // The report page's side nav is stuck too, but at the side, so it doesn't count.
  function barHeight() {
    var h = 0;
    document.querySelectorAll("header.bar, nav.toc").forEach(function (bar) {
      var pos = getComputedStyle(bar).position, r = bar.getBoundingClientRect();
      if ((pos === "fixed" || pos === "sticky") && r.width > innerWidth * 0.6 && r.top <= 1) h = Math.max(h, r.bottom);
    });
    return h;
  }
  function bring(e) {
    var r = e.getBoundingClientRect();
    var narrow = innerWidth < NARROW;
    var room = narrow ? innerHeight * 0.5 : innerHeight * 0.6;
    if (r.height > room || narrow) {
      e.scrollIntoView({ block: "start" });
      window.scrollBy(0, -(barHeight() + 12));
    } else {
      e.scrollIntoView({ block: "center" });
    }
  }
  function layout() {
    if (card.hidden) return;
    var narrow = innerWidth < NARROW;
    card.classList.toggle("narrow", narrow);
    if (!target || !target.isConnected) {
      ring.hidden = true;
      card.style.left = "";
      card.style.top = "";
      card.style.right = "1rem";
      card.style.bottom = "1rem";
      return;
    }
    var r = target.getBoundingClientRect(), pad = 4;
    ring.hidden = false;
    ring.style.left = (r.left - pad) + "px";
    ring.style.top = (r.top - pad) + "px";
    ring.style.width = (r.width + 2 * pad) + "px";
    ring.style.height = (r.height + 2 * pad) + "px";
    if (narrow) { card.style.right = ""; card.style.bottom = ""; return; }
    var w = card.offsetWidth, h = card.offsetHeight, gap = 12, lo = barHeight() + 8, hi = innerHeight - 8;
    // Below the anchor, else above it, else docked in the corner: never off the screen.
    var top = [r.bottom + gap, r.top - h - gap].filter(function (t) { return t >= lo && t + h <= hi; })[0];
    if (top === undefined) {
      card.style.left = "";
      card.style.top = "";
      card.style.right = "1rem";
      card.style.bottom = "1rem";
      return;
    }
    card.style.right = "";
    card.style.bottom = "";
    card.style.left = Math.max(8, Math.min(r.left, innerWidth - w - 8)) + "px";
    card.style.top = top + "px";
  }
  var queued = false;
  function relayout() {
    if (queued) return;
    queued = true;
    requestAnimationFrame(function () { queued = false; layout(); });
  }
  addEventListener("scroll", relayout, true);
  addEventListener("resize", relayout);

  function focusCard() {
    title.focus({ preventScroll: true });
    // A page load with a hash can take focus back as the browser scrolls to it.
    setTimeout(function () {
      if (!card.hidden && document.activeElement !== host) title.focus({ preventScroll: true });
    }, 300);
  }

  function show(n) {
    var my = ++token;
    var s = T.steps[n - 1];
    current = n;
    showStart(false);
    count.textContent = "Stop " + n + " of " + T.steps.length;
    title.textContent = s.title;
    text.textContent = s.text;
    back.disabled = n === 1;
    next.textContent = n === T.steps.length ? "Finish" : "Next";
    target = null;
    card.hidden = false;
    layout();
    focusCard();
    var t0 = Date.now();
    (function poll() {
      if (my !== token) return;
      var e = find(s.anchor);
      if (e) {
        target = e;
        bring(e);
        layout();
        // A view that draws late, as Explore's, may move focus to its own heading.
        if (document.activeElement !== host) focusCard();
        // A link with a hash makes the browser jump there after load. Bring the anchor back once.
        setTimeout(function () {
          if (my !== token || target !== e) return;
          var r = e.getBoundingClientRect();
          if (r.bottom < 0 || r.top > innerHeight) { bring(e); layout(); }
        }, 400);
        return;
      }
      if (Date.now() - t0 < WAIT_MS) setTimeout(poll, POLL_MS);
    })();
  }

  // A move on the same page pushes a history entry, so the browser's Back steps back one stop.
  // pushState fires no hashchange, and the viewer redraws on one, so the tour fires it.
  function moveTo(url, push) {
    var was = location.hash;
    history[push ? "pushState" : "replaceState"](null, "", url);
    if (HERE === "viewer" && location.hash !== was) dispatchEvent(new HashChangeEvent("hashchange"));
  }

  function go(n) {
    var s = T.steps[n - 1];
    if (s.page !== HERE) {
      var u = pageUrl(s.page);
      u.searchParams.set("tour", String(n));
      // Only the viewer gets the route as its hash. On the report page the browser's own jump
      // to a hash after load would move the page from under the card.
      if (s.route && s.page === "viewer") u.hash = s.route;
      location.assign(u.href);
      return;
    }
    var hash = HERE === "viewer" ? (s.route && !onRoute(s.route) ? "#" + s.route : undefined) : "";
    moveTo(withStop(n, hash), true);
    show(n);
  }

  function stop() {
    token++;
    current = 0;
    target = null;
    card.hidden = true;
    ring.hidden = true;
    showStart(true);
    history.replaceState(history.state, "", withStop(0));
  }

  back.addEventListener("click", function () { if (current > 1) go(current - 1); });
  next.addEventListener("click", function () {
    if (current < T.steps.length) go(current + 1); else stop();
  });
  close.addEventListener("click", stop);
  start.addEventListener("click", function () { go(1); });
  if (navStart) navStart.addEventListener("click", function () { go(1); });
  document.addEventListener("keydown", function (e) {
    if (!current || e.altKey || e.ctrlKey || e.metaKey) return;
    if (e.key === "Escape") { e.preventDefault(); stop(); return; }
    // Arrows step only while focus is on the card or nowhere, so the page's own keys keep working.
    var a = document.activeElement;
    if (a !== host && a !== document.body && a !== null) return;
    if (e.key === "ArrowRight" && current < T.steps.length) { e.preventDefault(); go(current + 1); }
    if (e.key === "ArrowLeft" && current > 1) { e.preventDefault(); go(current - 1); }
  });
  // The reader followed a link or pressed Back: read the stop again and find its anchor.
  addEventListener("popstate", function () {
    var n = stopNo();
    if (!n) { if (current) { token++; current = 0; card.hidden = true; ring.hidden = true; showStart(true); } return; }
    if (n !== current || !target || !target.isConnected) show(n);
  });
  addEventListener("hashchange", function () {
    if (current && (!target || !target.isConnected)) show(current);
  });

  function boot() {
    document.body.appendChild(host);
    var n = stopNo();
    if (!n) { showStart(true); return; }
    var s = T.steps[n - 1];
    if (s.page !== HERE) { go(n); return; }
    if (s.route && HERE === "viewer" && !onRoute(s.route)) moveTo(withStop(n, "#" + s.route), false);
    show(n);
  }
  if (document.body) boot(); else document.addEventListener("DOMContentLoaded", boot);
})();
