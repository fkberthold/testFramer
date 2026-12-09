// Entry references, on every view of the page. An ID such as char-3 names
// an entry in ../expectations.md, and intent-char-3 names the user's pick on
// it in ../picks.md. A bare ID means nothing to a reader, and the user found
// them in tests' Driver and Oracle lines with no way to look one up.
//
// Wherever an ID appears in the page's text (the docs, Explore, pick briefs,
// the gate panels), it becomes a link. Its hover gives the entry's claim,
// source and confidence, or the pick's question and answer. A click opens
// the file at that entry in the source panel, or as a plain page when the
// panel isn't there. A MutationObserver marks text as the other scripts
// draw it, so no view needs its own code.
//
// Both files are agent text that quotes the SUT, so this file builds DOM
// from text only. It never sets innerHTML.
(function () {
  "use strict";

  var DIR = new URL("../", location.href);
  // Not inside a path or a longer name, as in logs/plan/char-3/run.log.
  var REF = /(?<![\w\/.-])(intent-)?((?:dict|doc|inv|char)-\d+)(?![\w\/-])/g;
  var KIND = {
    dict: "the user's own words", doc: "the SUT's docs", inv: "an invariant",
    char: "a characterization: what the code does now, recorded by running it"
  };
  var POLL_MS = 10000;
  var SKIP = "pre, a, textarea, input, select, script, style, #tip, .entry-ref, h1";
  var entries = {}, picks = {}, texts = {};

  function str(v) { return v === null || v === undefined ? "" : String(v); }

  // "### char-3 (rank 4) [claude]" then "Field: value" lines until a blank.
  function parseEntries(text) {
    var out = {}, cur = null;
    text.split("\n").forEach(function (line, i) {
      var m = line.match(/^### ((?:dict|doc|inv|char)-\d+)\b/);
      if (m) { cur = out[m[1]] = { id: m[1], line: i + 1 }; return; }
      if (!line.trim()) { cur = null; return; }
      var f = cur && line.match(/^([A-Z][a-z-]*):\s*(.*)$/);
      if (f && cur[f[1]] === undefined) cur[f[1]] = f[2];
    });
    return out;
  }

  // "## intent-char-3" then "Field: value" lines until the next ##.
  function parsePicks(text) {
    var out = {}, cur = null;
    text.split("\n").forEach(function (line, i) {
      var m = line.match(/^## (intent-(?:dict|doc|inv|char)-\d+)\b/);
      if (m) { cur = out[m[1]] = { id: m[1], line: i + 1 }; return; }
      if (/^## /.test(line)) { cur = null; return; }
      var f = cur && line.match(/^([A-Z][a-z-]*):\s*(.*)$/);
      if (f && cur[f[1]] === undefined) cur[f[1]] = f[2];
    });
    return out;
  }

  function clip(s, n) { s = str(s); return s.length > n ? s.slice(0, n - 1) + "…" : s; }

  function tipFor(id, intent) {
    var e = entries[id];
    var about = e ? id + ", from " + KIND[id.split("-")[0]] + ".\n" + clip(e.Claim, 600) +
      (e.Source ? "\nSource: " + clip(e.Source, 200) : "") +
      (e.Confidence ? "\nConfidence: " + clip(e.Confidence, 200) : "") :
      id + " isn't in expectations.md.";
    if (!intent) return about + (e ? "\nClick to open it in expectations.md." : "");
    var p = picks["intent-" + id];
    if (!p) return "intent-" + id + " is the user's pick on " + id + ". It isn't in picks.md.\n\n" + about;
    return "intent-" + id + ", the user's pick on whether " + id + " is what's meant.\n" + clip(p.Q, 400) +
      (p.Pick ? "\nPick: " + clip(p.Pick, 120) : "") + "\nClick to open it in picks.md.\n\n" + about;
  }

  function target(id, intent) {
    var p = intent ? picks["intent-" + id] : null;
    if (p) return { file: "picks.md", line: p.line };
    var e = entries[id];
    return e ? { file: "expectations.md", line: e.line } : null;
  }

  function dress(a) {
    var id = a.dataset.entry, intent = a.dataset.intent === "1";
    a.dataset.tip = tipFor(id, intent);
    var t = target(id, intent);
    if (t) {
      var url = new URL(t.file, DIR);
      a.href = url.pathname + "#L" + t.line;
      a.dataset.source = url.pathname;
      a.dataset.line = String(t.line);
    } else {
      a.removeAttribute("href");
      delete a.dataset.source;
    }
  }

  function markText(node) {
    var text = node.data, last = 0, m, frag = null;
    REF.lastIndex = 0;
    while ((m = REF.exec(text))) {
      frag = frag || document.createDocumentFragment();
      if (m.index > last) frag.appendChild(document.createTextNode(text.slice(last, m.index)));
      var a = document.createElement("a");
      a.className = "term entry-ref";
      a.tabIndex = 0;
      a.textContent = m[0];
      a.dataset.entry = m[2];
      a.dataset.intent = m[1] ? "1" : "0";
      dress(a);
      frag.appendChild(a);
      last = m.index + m[0].length;
    }
    if (!frag) return;
    if (last < text.length) frag.appendChild(document.createTextNode(text.slice(last)));
    node.replaceWith(frag);
  }

  function mark(root) {
    if (!root || (root.nodeType === 1 && root.closest(SKIP))) return;
    if (root.nodeType === 3) {
      if (root.parentNode && !root.parentNode.closest(SKIP)) markText(root);
      return;
    }
    if (root.nodeType !== 1) return;
    var walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, {
      acceptNode: function (n) {
        REF.lastIndex = 0;
        if (!REF.test(n.data)) return NodeFilter.FILTER_REJECT;
        return n.parentNode.closest(SKIP) ? NodeFilter.FILTER_REJECT : NodeFilter.FILTER_ACCEPT;
      }
    });
    var found = [];
    while (walker.nextNode()) found.push(walker.currentNode);
    found.forEach(markText);
  }

  function fetchText(name) {
    return fetch(new URL(name, DIR), { cache: "no-store" }).then(function (r) {
      return r.ok ? r.text() : "";
    }, function () { return ""; });
  }

  // Both files only grow during a run. When either changes, every reference
  // on the page gets its new hover and target.
  function refresh() {
    return Promise.all([fetchText("expectations.md"), fetchText("picks.md")]).then(function (t) {
      if (t[0] === texts.e && t[1] === texts.p) return;
      texts = { e: t[0], p: t[1] };
      entries = parseEntries(t[0]);
      picks = parsePicks(t[1]);
      document.querySelectorAll("a.entry-ref").forEach(dress);
    });
  }

  var pending = [], queued = false;
  function flush() {
    queued = false;
    var nodes = pending;
    pending = [];
    nodes.forEach(function (n) { if (n.isConnected) mark(n); });
  }
  new MutationObserver(function (records) {
    records.forEach(function (r) {
      r.addedNodes.forEach(function (n) { pending.push(n); });
      if (r.type === "characterData") pending.push(r.target);
    });
    if (pending.length && !queued) { queued = true; requestAnimationFrame(flush); }
  }).observe(document.body, { childList: true, subtree: true, characterData: true });

  // A click opens the entry in viewer.js's source panel, else as a page.
  document.addEventListener("click", function (e) {
    var a = e.target.closest && e.target.closest("a.entry-ref");
    if (!a) return;
    e.preventDefault();
    e.stopPropagation();
    if (!a.dataset.source) return;
    if (window.framerOpenSource) window.framerOpenSource(a.dataset.source, a.dataset.line, "");
    else location.href = a.href;
  }, true);

  refresh().then(function () { mark(document.body); });
  // A static export (testFramer-1mq.3) never changes, so it isn't polled.
  var root = document.documentElement;
  if (!(root && root.hasAttribute("data-snapshot"))) setInterval(refresh, POLL_MS);
  window.framerEntries = { mark: mark, refresh: refresh, parseEntries: parseEntries, parsePicks: parsePicks, tipFor: tipFor };
})();
