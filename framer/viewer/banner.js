// The capability banner (testFramer-own.170). A capability whose checks
// all pass merges on its own, so the user hasn't read it yet. Each one
// ../gate-log.md logs as an auto merge with "Kind: capability", and no read
// or rework event names since, shows here on every tab until he reads it.
// Each shows its "explain this capability" summary from
// ../explain/<id>.md, which ask.py explain writes once after the merge.
//
// gate-log.md and the summaries are agent text, so this file builds DOM
// from text only. It never sets innerHTML.
(function () {
  "use strict";

  var DOCDIR = new URL("../", location.href);
  var POLL_MS = 5000;
  var ID = /^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$/;
  var bar = document.getElementById("cap-banner");
  // A static export (testFramer-1mq.3) has no reader to wait for.
  if (!bar || document.documentElement.hasAttribute("data-snapshot")) return;
  var last = "";

  function get(path) {
    return fetch(new URL(path, DOCDIR), { cache: "no-store" }).then(function (r) {
      return r.ok ? r.text() : "";
    }, function () { return ""; });
  }

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  // Unread capabilities in merge order, each {id, t}.
  function unread(log) {
    var caps = [], at = {}, done = {}, cur = null;
    log.split("\n").forEach(function (line) {
      var m = /^## T\+(\d+) (auto|live|stop|read|rework) (\S+)$/.exec(line);
      if (m) {
        cur = m[2] === "auto" && ID.test(m[3]) ? m[3] : null;
        if (cur) at[cur] = m[1];
        if (m[2] === "read" || m[2] === "rework") done[m[3]] = true;
        return;
      }
      if (/^## /.test(line)) { cur = null; return; }
      if (cur && line === "Kind: capability" && caps.indexOf(cur) < 0) caps.push(cur);
    });
    return caps.filter(function (id) { return !done[id]; }).map(function (id) { return { id: id, t: at[id] }; });
  }

  function paint(items, sums) {
    var key = JSON.stringify([items, sums]);
    if (key === last) return;
    last = key;
    while (bar.firstChild) bar.removeChild(bar.firstChild);
    bar.hidden = items.length === 0;
    if (!items.length) return;
    bar.appendChild(el("p", "cap-head", items.length + " capabilit" + (items.length === 1 ? "y" : "ies") +
      " merged on " + (items.length === 1 ? "its" : "their") + " checks and wait for your read."));
    items.forEach(function (it, i) {
      var row = el("div", "cap-item");
      row.appendChild(el("strong", null, "T+" + it.t + " " + it.id));
      var s = (sums[i] || "").trim();
      row.appendChild(el("p", "cap-sum" + (s ? "" : " muted"), s || "Summary pending. Ask explains it once it's written."));
      var a = el("a", null, "Read it in the queue");
      a.href = "#BUILD/read-queue";
      row.appendChild(a);
      bar.appendChild(row);
    });
  }

  function poll() {
    return get("gate-log.md").then(function (log) {
      var items = unread(log || "");
      return Promise.all(items.map(function (it) { return get("explain/" + it.id + ".md"); })).then(function (sums) {
        paint(items, sums.map(function (s) { return (s || "").slice(0, 2000); }));
      });
    });
  }

  setInterval(function () { if (!document.hidden) poll(); }, POLL_MS);
  poll();
})();
