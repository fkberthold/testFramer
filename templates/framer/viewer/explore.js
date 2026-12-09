// The Explore tab: linked views over what the harness built, drawn from the
// tree that skills/framer-run/explore.py writes at recon final, after each
// merge and at wrap (skills/framer-run/tree/TREE.md). explore/tree.json
// holds the project and group levels. Each group's files sit in their own
// chunk, fetched when a view zooms into them. Each view has a hash address,
// so a doc row can link straight to it:
//   #explore/map[/before|after|gain]           the project, one tile per group
//   #explore/group/<group>[/before|after|gain] a group, one tile per file
//   #explore/file/<file>[/before|after][/tree][/L<n>][/test/<test>]
//   #explore/code/<path>[/<function>|/L<a>[-L<b>]]  a function, real line numbers, cited lines marked
//   #explore/tests, #explore/test/<test>
//   #explore/stakes, #explore/stake/<stake-1 or area-2>
// <file> is a basename, or a path when two files share one. The export's
// guided tour (testFramer-9hl) points at data-tour hooks: test-why,
// code-line and map-lead. Every SUT,
// harness and agent string goes in as text. The one innerHTML is
// highlight.js output, which escapes every character, as in viewer.js.
// What a run hasn't measured yet says so, never 0.
(function () {
  "use strict";

  var box = document.getElementById("explore");
  var doc = document.getElementById("doc");
  var stamp = document.getElementById("stamp");
  if (!box) return;
  var DATA_URL = new URL("explore/tree.json", location.href);
  var POLL_MS = 3000;
  var PHONE = window.matchMedia("(max-width: 860px)");
  // When each measure first appears, for one not measured yet.
  var WHEN = {
    before: "Recon's coverage step measures it.",
    after: "The end-of-run measure (wrap) takes it in the Gain step.",
    covers: "Wrap measures it in the Trace step, one test at a time.",
    reruns: "Wrap reruns the harness in the Trace step.",
    kills: "Wrap runs each killed mutant against every test in the Trace step.",
    mutants_after: "Wrap reruns the mutants against the harness.",
    trace: "Wrap writes harness/trace.tsv."
  };
  // A run's stage in plain words, as viewer.js's bar says it.
  var STAGE_WORD = {
    setup: "setting up", recon: "first look (recon)", picks: "waiting for the user's answers", plan: "planning",
    build: "building tests", wrap: "measuring and writing up", done: "finished"
  };
  // Survivor classes hidden by default (testFramer-own.151). The map, the
  // file view and the stakes count with the same filter.
  var HIDE = ["equivalent", "wording-only"];
  // Worst first, for a line's collapsed mutant row.
  var CLASS_RANK = ["behavior", "documented-message", "unclassified", "wording-only", "equivalent"];
  var SHOW_ALL = false;
  try { SHOW_ALL = localStorage.getItem("explore.showAll") === "1"; } catch (e) { SHOW_ALL = false; }

  var D = null, RAW = null;
  var GROUPS = [], GBYID = {}, FILES = [], FILEMAP = {}, BYKEY = {}, GOF = {}, TESTS = [], TBYKEY = {};
  var CHUNKS = {}, hlCache = {};

  // ---- small helpers ----
  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined && text !== null) e.textContent = String(text);
    return e;
  }
  function add(parent) {
    for (var i = 1; i < arguments.length; i++) {
      var c = arguments[i];
      if (c === null || c === undefined || c === false) continue;
      parent.appendChild(typeof c === "string" || typeof c === "number" ? document.createTextNode(String(c)) : c);
    }
    return parent;
  }
  function link(text, hash, cls) {
    var a = el("a", cls, text);
    a.href = hash;
    return a;
  }
  function badge(text, kind, tip) {
    var b = el("span", "badge " + kind, text);
    if (tip) b.title = tip;
    return b;
  }
  function str(v) { return v === null || v === undefined ? "" : String(v); }
  function pct(a, b) { return b ? (100 * a / b) : 0; }
  function fmt(p) { return p.toFixed(1) + "%"; }
  function enc(s) { return encodeURIComponent(s); }
  function fileHash(f) { return "#explore/file/" + enc(f.key); }
  function testHash(t) { return "#explore/test/" + enc(t.key); }
  function stakeHash(id) { return "#explore/stake/" + enc(id.replace(" ", "-")); }
  function goRow(tr, hash) {
    tr.className = (tr.className ? tr.className + " " : "") + "go";
    tr.tabIndex = 0;
    tr.addEventListener("click", function (e) { if (!e.target.closest("a")) location.hash = hash; });
    tr.addEventListener("keydown", function (e) { if (e.key === "Enter") location.hash = hash; });
  }
  function table(heads, numeric) {
    var wrap = el("div", "table-wrap");
    var t = el("table");
    var tr = el("tr");
    heads.forEach(function (h, i) { tr.appendChild(el("th", numeric && numeric[i] ? "num" : "", h)); });
    add(t, add(el("thead"), tr));
    var body = el("tbody");
    t.appendChild(body);
    wrap.appendChild(t);
    return { wrap: wrap, body: body };
  }
  function td(text, cls) { return el("td", cls, text); }
  function seg(options, current, onPick) {
    var s = el("div", "seg");
    s.setAttribute("role", "group");
    options.forEach(function (o) {
      var b = el("button", "", o[1]);
      b.type = "button";
      b.setAttribute("aria-pressed", o[0] === current ? "true" : "false");
      if (o[2]) { b.disabled = true; b.title = o[2]; }
      b.addEventListener("click", function () { onPick(o[0]); });
      s.appendChild(b);
    });
    return s;
  }
  function setHash(h) { history.replaceState(null, "", h); }
  // A measure the run hasn't reached yet, and when it will.
  function notYet(what, key) {
    return add(el("div", "notmeasured"), el("b", "", what + ": not measured yet. "), WHEN[key] || "");
  }
  function outcomeBadge(o) {
    if (!o) return badge("not run", "b-off");
    var k = { killed: "b-good", timeout: "b-good", survived: "b-bad", "no-tests": "b-off" }[o] || "b-warn";
    // A stale result came before a later merge reached the mutant, so it's unknown (testFramer-7qn).
    return badge(o === "no-tests" ? "no tests" : o, k, o === "stale" ? STALE : undefined);
  }
  var STALE = "its last result came before a later merge reached it, so it's unknown until it runs again";
  function triageBadge(tr) {
    if (!tr) return null;
    var k = tr["class"] === "behavior" ? "b-bad" : "b-off";
    return badge(str(tr["class"]) + (tr.equivalent === "likely" ? ", likely equivalent" : ""), k, str(tr.why));
  }
  // The layer a test sits in, from its path, harness/<layer>/ (testFramer-u2w).
  var LAYERS = {
    unit: ["Unit", "one function or class alone, called directly"],
    component: ["Component", "one module with its real collaborators, called in-process"],
    api: ["API", "the project's API, over its real interface"],
    e2e: ["E2E", "the whole program, run the way a user runs it"]
  };
  function layerOf(t) { return ((str(t.file).match(/^harness\/([^/]+)\//) || [])[1]) || ""; }
  function layerBadge(t) {
    var l = layerOf(t), d = LAYERS[l];
    return badge(d ? d[0] : (l || "no layer"), "b-info", d ? d[0] + " test: " + d[1] + "." : "");
  }
  function kindBadge(k) { return badge(str(k) || "no kind", k === "spec" ? "b-info" : "b-warn"); }
  function M(k) { return !!(D && D.measured && D.measured[k]); }

  // ---- syntax highlighting, the viewer's way ----
  // highlight.js output holds only <span class="..">, </span> and escaped
  // text. Cut it at newlines, closing and reopening the spans that cross.
  function splitHighlighted(html) {
    var lines = [], open = [], cur = "";
    var re = /(<span[^>]*>)|(<\/span>)|(\n)|([^<\n]+)/g;
    var m;
    while ((m = re.exec(html))) {
      if (m[1]) { cur += m[1]; open.push(m[1]); }
      else if (m[2]) { cur += m[2]; open.pop(); }
      else if (m[3]) { lines.push(cur + "</span>".repeat(open.length)); cur = open.join(""); }
      else cur += m[4];
    }
    lines.push(cur);
    return lines;
  }
  var LANG = { py: "python", js: "javascript", ts: "typescript", go: "go", rb: "ruby", java: "java", rs: "rust",
    sh: "bash", c: "c", h: "c", kt: "kotlin", cs: "csharp", scala: "scala", php: "php" };
  function codeLines(key, path, text) {
    if (hlCache[key]) return hlCache[key];
    var src = str(text).replace(/\n$/, "");
    var lang = LANG[(path.split(".").pop() || "").toLowerCase()];
    var out;
    if (lang && window.hljs && hljs.getLanguage(lang)) {
      out = { html: true, lines: splitHighlighted(hljs.highlight(src, { language: lang, ignoreIllegals: true }).value) };
    } else {
      out = { html: false, lines: src.split("\n") };
    }
    hlCache[key] = out;
    return out;
  }
  function setCode(span, hl, i) {
    // hl.html: highlight.js escaped every character of the source.
    if (hl.html) span.innerHTML = hl.lines[i] || ""; else span.textContent = hl.lines[i] || "";
  }

  // ---- data indexes ----
  function index() {
    GROUPS = []; GBYID = {}; FILES = []; FILEMAP = {}; BYKEY = {}; GOF = {}; TESTS = []; TBYKEY = {}; hlCache = {};
    D.project = D.project || { name: "", groups: [], totals: null };
    D.tests = D.tests || [];
    D.expectations = D.expectations || [];
    D.stakes = D.stakes || { user: [], areas: [], risk: [] };
    D.measured = D.measured || {};
    D.reports = D.reports || {};
    D.stakes.user = (D.stakes.user || []).map(function (s, i) {
      return typeof s === "string" ? { id: "stake " + (i + 1), n: i + 1, text: s } : s;
    });
    D.stakes.areas = (D.stakes.areas || []).map(function (a, i) {
      a.rank = a.rank || i + 1;
      a.id = str(a.id) || "area " + a.rank;
      return a;
    });
    (D.project.groups || []).forEach(function (g) {
      g.files = g.files || [];
      GROUPS.push(g);
      GBYID[g.id] = g;
      g.files.forEach(function (f) {
        f.key = str(f.key) || f.path;
        FILEMAP[f.path] = f;
        BYKEY[f.key] = f;
        GOF[f.path] = g;
        if (fileNums(f).s > 0) FILES.push(f);
      });
    });
    TESTS = D.tests;
    TESTS.forEach(function (t, i) {
      t.idx = i;
      t.key = str(t.key) || str(t.id);
      t.entries = t.entries || [];
      t.stakes = t.stakes || [];
      TBYKEY[t.key] = t;
    });
  }
  function findFile(name) {
    if (!name) return null;
    if (BYKEY[name]) return BYKEY[name];
    if (FILEMAP[name]) return FILEMAP[name];
    if (FILEMAP["sut/" + name]) return FILEMAP["sut/" + name];
    var hits = Object.keys(FILEMAP).filter(function (p) { return p === name || p.slice(-name.length - 1) === "/" + name; });
    return hits.length === 1 ? FILEMAP[hits[0]] : null;
  }
  function findTest(name) {
    if (!name) return null;
    if (TBYKEY[name]) return TBYKEY[name];
    var hits = TESTS.filter(function (t) { return t.id === name || t.name === name || t.name.split("::").pop() === name; });
    return hits.length ? hits[0] : null;
  }
  // Every count on one side, so the parts add up to the total (testFramer-7qn).
  // The scored base is the docs' base: run, less those left out as
  // equivalent or wording-only (testFramer-1mq.14).
  function mutLine(c) {
    return c.killed + " killed, " + (c.survived + c.hidden - c.leftOut) + " survived, " + c["no-tests"] + " on lines no test runs" +
      (c.other ? ", " + c.other + " stale or other" : "") + ", of " + c.scored + " scored" +
      (c.leftOut ? " (" + c.total + " run, " + c.leftOut + " left out as equivalent or wording-only)" : "") + ".";
  }
  // ", 3 hidden" after a survivor count the filter cut, else "".
  function hid(c) { return c.hidden ? ", " + c.hidden + " hidden" : ""; }
  function hidden(cls) { return !SHOW_ALL && HIDE.indexOf(cls || "unclassified") >= 0; }
  // A node's mutant counts on one side, with the filter applied to survivors.
  function nodeMuts(totals, side) {
    var m = totals && totals.mutants ? totals.mutants[side] : null;
    var c = { killed: 0, survived: 0, "no-tests": 0, other: 0, total: 0, behavior: 0, hidden: 0, leftOut: 0, scored: 0, measured: !!m };
    if (!m) return c;
    c.killed = m.killed; c["no-tests"] = m.no_tests; c.other = m.other; c.total = m.total;
    c.leftOut = m.left_out || 0; c.scored = m.total - c.leftOut;
    Object.keys(m.survived_by_class || {}).forEach(function (k) {
      var n = m.survived_by_class[k];
      if (hidden(k)) c.hidden += n; else c.survived += n;
      if (k === "behavior") c.behavior += n;
    });
    return c;
  }
  function mutCounts(rel, side) {
    return nodeMuts(rel ? (FILEMAP[rel] || {}).totals : D.project.totals, side);
  }
  function pair(c) { return c ? { c: c[0], t: c[1] } : null; }
  function levelNums(totals) {
    var b = pair(totals && totals.lines.before), a = pair(totals && totals.lines.after);
    var s = (a || b || { t: 0 }).t;
    var pb = b ? pct(b.c, b.t) : null, pa = a ? pct(a.c, a.t) : null;
    return { s: s, b: b ? b.c : null, a: a ? a.c : null, pb: pb, pa: pa,
      gain: a && b ? a.c - b.c : null, pts: a && b ? pa - pb : null };
  }
  function fileNums(f) { return levelNums(f.totals); }
  // Lines a test runs in a file: at load, beyond, and lines only it runs.
  function reach(t, rel) {
    var fp = t.footprint && t.footprint[rel];
    return fp ? { lines: fp.lines, load: fp.load, beyond: fp.beyond, only: fp.only } : { lines: 0, load: 0, beyond: 0, only: 0 };
  }
  function pctOr(p) { return p === null ? "not measured yet" : fmt(p); }
  function groupHash(g, mode) { return "#explore/group/" + enc(g.id) + (mode ? "/" + mode : ""); }

  // A group's chunk, fetched once. Its name holds its content hash, so a
  // cached one never goes stale. A 404 means a newer index replaced it.
  function chunk(g) {
    if (CHUNKS[g.chunk]) return Promise.resolve(CHUNKS[g.chunk]);
    return fetch(new URL("explore/" + g.chunk, location.href), { cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error("explore/" + g.chunk + ": HTTP " + r.status);
      return r.json();
    }).then(function (c) {
      var byPath = {};
      (c.files || []).forEach(function (f) { byPath[f.path] = f; });
      c.byPath = byPath;
      CHUNKS[g.chunk] = c;
      return c;
    });
  }

  // ---- the frame: sub tabs and a lead ----
  function frame(view) {
    box.replaceChildren();
    window.onresize = null;
    var nav = el("nav", "subtabs");
    nav.setAttribute("aria-label", "Explore views");
    [["map", "Map"], ["file", "File"], ["tests", "Tests"], ["stakes", "Stakes"]].forEach(function (v) {
      var a = link(v[1], "#explore/" + v[0]);
      a.setAttribute("aria-current", v[0] === view ? "page" : "false");
      nav.appendChild(a);
    });
    var info = el("span", "note");
    var snap = document.documentElement.hasAttribute("data-snapshot");
    info.textContent = "Run " + str(D.run) + (D.stage && !snap ? ", " + (STAGE_WORD[D.stage] || D.stage) : "") + ". Data written " +
      str(D.generated).replace("T", " ");
    add(nav, info);
    box.appendChild(nav);
  }
  // The filter on survivor classes, with the count it hides.
  function filterToggle(nHidden, rerender) {
    var wrap = el("span", "filter note");
    if (!nHidden && !SHOW_ALL) return null;
    var b = el("button", "", SHOW_ALL ? "Hide wording-only and equivalent" : "Show " + nHidden + " hidden");
    b.type = "button";
    b.setAttribute("aria-pressed", SHOW_ALL ? "true" : "false");
    b.addEventListener("click", function () {
      SHOW_ALL = !SHOW_ALL;
      try { localStorage.setItem("explore.showAll", SHOW_ALL ? "1" : "0"); } catch (e) { /* private window */ }
      rerender();
    });
    add(wrap, SHOW_ALL ? "Showing every survivor. " : nHidden + " wording-only or equivalent survivor" + (nHidden === 1 ? "" : "s") + " hidden. ", b);
    return wrap;
  }

  // ---- view 1: the zoomable map ----
  // Coverage diverges at 50%: red below, green above, gray at the middle.
  // Gain is one hue, light to dark.
  function covColor(p) {
    if (p === null) return "var(--gray-bg)";
    if (p < 50) return "color-mix(in oklab, var(--red) " + Math.round((50 - p) / 50 * 48) + "%, var(--gray-bg))";
    return "color-mix(in oklab, var(--green) " + Math.round((p - 50) / 50 * 48) + "%, var(--gray-bg))";
  }
  function gainColor(pts) {
    return "color-mix(in oklab, var(--blue) " + Math.round(Math.min(1, Math.max(0, pts || 0) / 40) * 55) + "%, var(--gray-bg))";
  }
  // Child tiles laid out by d3-hierarchy's squarified treemap, as links.
  function treemap(host, items) {
    host.replaceChildren();
    var W = host.clientWidth, H = host.clientHeight;
    if (!W || !H || !items.length) return;
    var root = d3.hierarchy({ children: items }).sum(function (d) { return d.children ? 0 : Math.max(d.v, 1); })
      .sort(function (a, b) { return b.value - a.value; });
    d3.treemap().size([W, H]).paddingInner(2).tile(d3.treemapSquarify)(root);
    root.leaves().forEach(function (n) {
      var it = n.data, w = n.x1 - n.x0, h = n.y1 - n.y0;
      var a = link("", it.hash, "tile");
      a.setAttribute("role", "listitem");
      a.style.left = n.x0 + "px"; a.style.top = n.y0 + "px";
      a.style.width = w + "px"; a.style.height = h + "px";
      a.style.background = it.color;
      if (w < 110 || h < 60) a.classList.add("small");
      if (w < 70) a.classList.add("tiny");
      add(a, el("span", "t-name", it.name), it.kind ? el("span", "t-kind", it.kind) : null, el("span", "t-val", it.val),
        it.surv ? el("span", "t-mut", "◆ " + it.surv + " survived") : null);
      a.title = it.tip;
      host.appendChild(a);
    });
  }
  function tileVal(n, mode) {
    if (mode === "before") return { val: pctOr(n.pb) + (n.b === null ? "" : " (" + n.b + " of " + n.s + ")"), color: covColor(n.pb) };
    if (mode === "after") return { val: pctOr(n.pa) + (n.a === null ? "" : " (" + n.a + " of " + n.s + ")"), color: covColor(n.pa) };
    return { val: n.gain === null ? "not measured yet" : "+" + n.gain + " lines, +" + n.pts.toFixed(1) + " pts", color: gainColor(n.pts) };
  }

  // A note per merge, newest first, from explore.py's notes (testFramer-own.128).
  function changeNotes() {
    var list = Array.isArray(D.notes) ? D.notes.slice(-5).reverse() : [];
    if (!list.length) return;
    var sec = el("div", "notes");
    add(sec, el("h2", "", "What changed"));
    var ul = el("ul");
    list.forEach(function (n) {
      var li = el("li");
      add(li, el("b", "", "Minute " + str(n.t) + ": " + str(n.id)), " merged" + (n.test ? ", test " + str(n.test) : "") + ". ");
      // The gate's kill check on the bead's branch, not the mutation run, so
      // these don't sum to the change in killed after (testFramer-7qn).
      // Kills with no test named fell to tests already on main, so a merge
      // isn't credited with the whole harness's kills (cold-read panel 2).
      if (n.kills_run) {
        var kn = (n.killed || []).length, own = Array.isArray(n.killed_own) ? n.killed_own.length : null;
        add(li, "Its kill check killed " + kn + " mutant" + (kn === 1 ? "" : "s") +
          (own === null ? "" : ", " + own + " by its own tests and " + (kn - own) + " by tests already on main") +
          ((n.survived || []).length ? ", " + n.survived.length + " survived" : "") + ". ");
      }
      var c = n.coverage;
      if (n.module && c && c.stmts) {
        var f = FILEMAP[n.module];
        add(li, f ? link(f.name, fileHash(f)) : str(n.module), ": " +
          (typeof c.before === "number" ? fmt(pct(c.before, c.stmts)) : "no coverage") + " before, " +
          (typeof c.after === "number" ? fmt(pct(c.after, c.stmts)) + " at the last measure, all merges in." : "after not measured yet."));
      }
      ul.appendChild(li);
    });
    sec.appendChild(ul);
    box.appendChild(sec);
  }

  // One level of the map. g is null for the project, else a group.
  function renderMap(mode, g) {
    var T = g ? g.totals : D.project.totals;
    var hasA = !!(T && T.lines.after), hasB = !!(T && T.lines.before);
    if (!mode || (mode !== "before" && !hasA)) mode = hasA ? "after" : "before";
    frame("map");
    var crumbs = el("div", "crumbs");
    add(crumbs, g ? link(str(D.project.name) || "Project", "#explore/map/" + mode) : el("b", "", str(D.project.name) || "Project"));
    if (g) add(crumbs, " / ", el("b", "", g.name), " ", el("span", "muted", str(g.kind) + ", " + str(g.lang)));
    box.appendChild(crumbs);
    add(box, el("h1", "", "Where do the tests reach?"));
    if (!hasB && !hasA && !GROUPS.length) {
      add(box, notYet("Coverage", "before"));
      return;
    }
    var n = levelNums(T);
    var survSide = M("mutants_after") ? "after" : "before";
    var mb = nodeMuts(T, "before"), ma = nodeMuts(T, "after");
    var lead = el("p", "lead");
    if (!g) lead.dataset.tour = "map-lead";
    add(lead, g ? "This " + str(g.kind) + " holds " + g.files.length + " file" + (g.files.length === 1 ? "" : "s") + ". "
      : GROUPS.length + " group" + (GROUPS.length === 1 ? "" : "s") + ", " + FILES.length + " measured files. ");
    if (hasB) add(lead, "Line coverage before the harness: ", el("b", "", fmt(n.pb)), ", " + n.b + " of " + n.s + " lines. ");
    if (hasA && hasB) add(lead, "After: ", el("b", "", fmt(n.pa)), ", ", el("b", "", "+" + n.gain), " lines. ");
    else if (hasA) add(lead, "After: ", el("b", "", fmt(n.pa)), ". ");
    else add(lead, "After: not measured yet. ");
    var br = T && (T.branches.after || T.branches.before);
    if (br) add(lead, "Branches " + (T.branches.after ? "after" : "before") + ": ", el("b", "", fmt(pct(br[0], br[1]))), ", " + br[0] + " of " + br[1] + ". ");
    var mx = ma.measured ? ma : mb;
    if (mx.measured) add(lead, "Mutants: ", el("b", "", String(mx.scored)), " scored" +
      (mx.leftOut ? ", of " + mx.total + " run, " + mx.leftOut + " left out as equivalent or wording-only" : "") + ". ");
    if (mb.measured) add(lead, "Killed before: ", el("b", "", String(mb.killed)), " of " + mb.scored + " scored. ");
    if (ma.measured) add(lead, "After: ", el("b", "", String(ma.killed)), " of " + ma.scored + " scored, with ",
      el("b", "", String(ma.survived + ma.hidden - ma.leftOut)), " survived a test that ran them and " + ma["no-tests"] + " on lines no test runs.");
    else if (mb.measured) add(lead, "After: not measured yet.");
    box.appendChild(lead);
    if (!g) changeNotes();
    if (!hasA) box.appendChild(notYet("After", "after"));
    if (D.reports.after && D.reports.after.derived) add(box, el("p", "note", "After is the " + D.reports.after.derived + ", since no combined report was written."));

    var controls = el("div", "row");
    var off = hasA ? null : "not measured yet";
    add(controls, seg([["before", "Before", hasB ? null : "not measured yet"], ["after", "After", off], ["gain", "Gain", off || (hasB ? null : "needs before")]], mode, function (m) {
      setHash(g ? groupHash(g, m) : "#explore/map/" + m); renderMap(m, g);
    }));
    var legend = el("div", "legend");
    var r = el("span", "ramp");
    if (mode === "gain") {
      [0, 10, 20, 30, 40].forEach(function (p) { var i = el("i"); i.style.background = gainColor(p); r.appendChild(i); });
      add(legend, "+0", r, "+40 points of line coverage");
    } else {
      [0, 25, 50, 75, 100].forEach(function (p) { var i = el("i"); i.style.background = covColor(p); r.appendChild(i); });
      add(legend, "0%", r, "100% line coverage " + mode);
    }
    add(legend, el("span", "", "Area: statements"), el("span", "t-mut", "◆ n: mutants run that survived " + survSide));
    add(controls, legend, filterToggle(nodeMuts(T, survSide).hidden, function () { renderMap(mode, g); }));
    box.appendChild(controls);

    // The children: groups at the project, files in a group.
    var kids = g ? g.files.filter(function (f) { return fileNums(f).s > 0; }).map(function (f) {
      var fn = fileNums(f), tv = tileVal(fn, mode), surv = nodeMuts(f.totals, survSide).survived;
      return { v: fn.s, name: f.name, hash: fileHash(f), val: tv.val, color: tv.color, surv: surv,
        tip: f.path + "\nbefore " + pctOr(fn.pb) + ", after " + pctOr(fn.pa) + "\n" + surv + " mutants run survived " + survSide };
    }) : GROUPS.map(function (gg) {
      var gn = levelNums(gg.totals), tv = tileVal(gn, mode), surv = nodeMuts(gg.totals, survSide).survived;
      return { v: gn.s, name: gg.name, kind: gg.files.length + " files", hash: groupHash(gg, mode), val: tv.val, color: tv.color, surv: surv,
        tip: gg.name + " (" + gg.kind + ", " + gg.lang + ")\nbefore " + pctOr(gn.pb) + ", after " + pctOr(gn.pa) + "\n" + surv + " mutants run survived " + survSide };
    }).filter(function (it) { return it.v > 0; });
    var tmap = el("div", "tmap");
    tmap.setAttribute("role", "list");
    tmap.setAttribute("aria-label", g ? "Files in " + g.name : "Groups");
    box.appendChild(tmap);
    function layout() { treemap(tmap, kids); }
    layout();
    window.onresize = layout;

    var card = el("div", "card");
    add(card, add(el("h2"), g ? "Every file " : "Every group ", el("span", "muted", "(the table view of the map)")));
    var t = table([g ? "File" : "Group", "Statements", "Before", "After", "Gain", "Killed", "Survived", "No tests", g ? "Tests" : "Files"], [0, 1, 1, 1, 1, 1, 1, 1, 1]);
    var rows = g ? g.files.filter(function (f) { return fileNums(f).s > 0; }).map(function (f) { return { node: f, hash: fileHash(f), label: f.key }; })
      : GROUPS.map(function (gg) { return { node: gg, hash: groupHash(gg), label: gg.name }; });
    rows.sort(function (x, y) {
      var a = levelNums(x.node.totals), b = levelNums(y.node.totals);
      return (hasA ? a.pa - b.pa : a.pb - b.pb) || (x.label < y.label ? -1 : 1);
    }).forEach(function (row) {
      var nn = levelNums(row.node.totals), mc = nodeMuts(row.node.totals, survSide);
      var last;
      if (g) last = M("covers") ? TESTS.filter(function (tt) { return reach(tt, row.node.path).beyond > 0; }).length : "not measured yet";
      else last = row.node.files.length;
      var tr = el("tr");
      var surv = mc.measured ? String(mc.survived) + (M("survivors_" + survSide) && mc.survived ? " (" + mc.behavior + " behavior)" : "") : "";
      add(tr, add(td(null, "mono"), link(row.label, row.hash)), td(nn.s, "num"), td(pctOr(nn.pb), "num"), td(pctOr(nn.pa), "num"),
        td(nn.gain === null ? "" : "+" + nn.gain, "num"), td(mc.measured ? mc.killed : "", "num"), td(surv, "num"),
        td(mc.measured ? mc["no-tests"] : "", "num"), td(last, "num"));
      goRow(tr, row.hash);
      t.body.appendChild(tr);
    });
    add(card, t.wrap, el("p", "note",
      "Mutant columns count the mutants run " + survSide + (SHOW_ALL ? "" : ", less the hidden wording-only and equivalent survivors") +
      ", so blank means none were run." + (g ? " Tests counts harness tests that reach past the file's load lines (imports and defs every test runs)." : " Click a group to zoom in.")));
    box.appendChild(card);
    window.scrollTo(0, 0);
  }

  // ---- view 2: a file ----
  function fileList(msg) {
    add(box, el("h1", "", "What exactly is missing in this file?"), el("p", "lead", msg));
    var t0 = table(["File", "Group", "Statements", "Before", "After"], [0, 0, 1, 1, 1]);
    FILES.forEach(function (ff) {
      var n = fileNums(ff), tr = el("tr");
      add(tr, add(td(null, "mono"), link(ff.key, fileHash(ff))), td(GOF[ff.path].name, "mono"), td(n.s, "num"), td(pctOr(n.pb), "num"), td(pctOr(n.pa), "num"));
      goRow(tr, fileHash(ff));
      t0.body.appendChild(tr);
    });
    box.appendChild(t0.wrap);
    window.scrollTo(0, 0);
  }
  function renderFile(name, sub) {
    var f = findFile(name);
    frame("file");
    if (!f) { fileList(name ? "No measured file is named " + name + ". Pick one." : "Pick a file."); return; }
    var g = GOF[f.path];
    if (CHUNKS[g.chunk]) { drawFile(f, g, CHUNKS[g.chunk].byPath[f.path], sub); return; }
    add(box, el("p", "lead", "Loading " + g.name + "..."));
    var want = location.hash;
    chunk(g).then(function (c) {
      if (location.hash !== want || !active()) return;
      frame("file");
      drawFile(f, g, c.byPath[f.path], sub);
    }).catch(function (e) {
      // The index moved on and dropped this chunk. Reload it and try again.
      stamp.textContent = String(e.message || e); stamp.className = "stamp err";
      RAW = null; load(true);
    });
  }

  function worstClass(ms, side) {
    var best = null;
    ms.forEach(function (m) {
      if (m.outcome[side] !== "survived") return;
      var k = m["class"][side] || "unclassified", r = CLASS_RANK.indexOf(k);
      if (r < 0) r = 2;
      if (best === null || r < best.r) best = { r: r, k: k };
    });
    return best ? best.k : null;
  }
  function lineState(cov, n) {
    if (!cov) return "";
    var b = cov.branches && cov.branches[String(n)];
    if (cov._miss === undefined) {
      cov._exec = new Set(cov.lines.hit || []);
      cov._miss = new Set(cov.lines.miss || []);
    }
    if (cov._exec.has(n)) return b && b.covered < b.total ? "part" : "cov";
    if (cov._miss.has(n)) return "miss";
    return "";
  }

  function drawFile(f, g, F, sub) {
    var rel = f.path, n = fileNums(f);
    if (!F) { fileList("The chunk for " + g.name + " doesn't hold " + rel + "."); return; }
    var bcov = F.coverage.before, acov = F.coverage.after;
    var side = sub.side || (acov ? "after" : "before");
    if (side === "after" && !acov) side = "before";
    var tree = sub.view === "tree";
    var focus = sub.test ? findTest(sub.test) : null;
    var loadSet = new Set(F.load || []);
    var lt = {};
    Object.keys(F.covers || {}).forEach(function (k) {
      var t = TBYKEY[k];
      if (!t) return;
      F.covers[k].forEach(function (ln) { (lt[ln] || (lt[ln] = [])).push(t.idx); });
    });
    var flines = focus && F.covers ? F.covers[focus.key] || [] : null;
    var focusSet = flines ? new Set(flines.filter(function (k) { return !loadSet.has(k); })) : null;
    var focusLoad = flines ? new Set(flines.filter(function (k) { return loadSet.has(k); })) : null;
    var covers = M("covers");
    var byLine = {}, mutById = {};
    (F.mutants || []).forEach(function (m) { (byLine[m.line] || (byLine[m.line] = [])).push(m); mutById[m.id] = m; });
    var nHidden = (F.mutants || []).filter(function (m) { return m.outcome[side] === "survived" && hidden(m["class"][side]); }).length;
    function shownMuts(ln) {
      return (byLine[ln] || []).filter(function (m) { return !(m.outcome[side] === "survived" && hidden(m["class"][side])); });
    }

    var fileDark = 0;
    (F.functions || []).forEach(function (fn) { fileDark += armsDark(fn, side); });
    var crumbs = el("div", "crumbs");
    add(crumbs, link(str(D.project.name) || "Project", "#explore/map"), " / ", link(g.name, groupHash(g)), " / ", f.path);
    box.appendChild(crumbs);
    var head = el("div", "filehead");
    var mb = nodeMuts(f.totals, "before"), ma = nodeMuts(f.totals, "after");
    var parts = acov ? Object.keys(acov.branches || {}).filter(function (k) { var b = acov.branches[k]; return b.covered < b.total; }).length : 0;
    add(head, el("h1", "", f.name),
      badge("before " + pctOr(n.pb), "b-off", n.b === null ? "not measured yet" : n.b + " of " + n.s + " lines, the project's own tests"),
      badge("after " + pctOr(n.pa), "b-info", n.a === null ? WHEN.after : n.a + " of " + n.s + " lines, both runs combined"),
      n.gain === null ? null : badge("+" + n.gain + " lines", "b-good"),
      parts ? badge(parts + " partial branches", "b-warn", "lines with at least one branch never taken, after") : null,
      fileDark ? link(fileDark + " arm" + (fileDark === 1 ? "" : "s") + " never taken " + side, fileHash(f) + "/" + side + "/tree", "badge b-bad") : null,
      ma.measured ? badge(ma.killed + " killed of " + ma.scored + " scored", ma.survived ? "b-bad" : "b-good",
        "mutants after. " + mutLine(ma) + " Before: " + mutLine(mb))
        : mb.measured ? badge(mb.killed + " killed of " + mb.scored + " scored, before", mb.survived ? "b-bad" : "b-good", mutLine(mb)) : null);
    box.appendChild(head);

    // The function level: one tile per function, sized by its lines.
    if ((F.functions || []).length) {
      var strip = el("div", "fnstrip");
      strip.setAttribute("aria-label", "Functions in " + f.name);
      var maxw = 0;
      F.functions.forEach(function (fn) { maxw = Math.max(maxw, (fn.lines[side] || fn.lines.before || [0, 0])[1]); });
      F.functions.forEach(function (fn) {
        var c = fn.lines[side];
        var p = c && c[1] ? pct(c[0], c[1]) : null;
        var a = link("", fileHash(f) + "/" + side + (tree ? "/tree" : "") + "/L" + fn.line, "fn");
        a.style.background = covColor(p);
        a.style.flexGrow = String(Math.max(1, (c || [0, 1])[1]));
        var dark = armsDark(fn, side);
        add(a, el("span", "t-name", fn.name), el("span", "t-val", c ? fmt(p) + " (" + c[0] + " of " + c[1] + ")" : "not measured yet"),
          dark ? el("span", "t-mut", dark + " arm" + (dark === 1 ? "" : "s") + " never taken") : null);
        a.title = fn.name + ", lines " + fn.line + "-" + fn.end;
        strip.appendChild(a);
      });
      box.appendChild(strip);
    }

    var controls = el("div", "row");
    add(controls, seg([["before", "Before", bcov ? null : "not measured yet"], ["after", "After", acov ? null : "not measured yet"]], side, function (s) {
      go(f, { side: s, test: sub.test, line: sub.line, view: sub.view });
    }), seg([["code", "Code"], ["tree", "Branch tree"]], tree ? "tree" : "code", function (v) {
      go(f, { side: side, test: sub.test, line: sub.line, view: v });
    }));
    var nextMiss = el("button", "", "Next uncovered");
    nextMiss.type = "button";
    var nextMut = el("button", "", "Next survivor");
    nextMut.type = "button";
    if (!tree) add(controls, nextMiss, nextMut);
    add(controls, filterToggle(nHidden, function () { frame("file"); drawFile(f, g, F, sub); }));
    if (focus) {
      var chip = el("span", "badge b-info wrap");
      add(chip, "footprint: " + focus.name + " ");
      var x = link("×", fileHash(f));
      x.title = "Clear the footprint";
      chip.appendChild(x);
      controls.appendChild(chip);
    }
    box.appendChild(controls);
    function sw(color, text) { var s = el("span"); var i = el("span", "sw"); i.style.background = color; add(s, i, text); return s; }
    if (tree) {
      var tl = el("div", "legend");
      add(tl, sw("var(--cov)", "taken"), sw("var(--miss)", "not taken"), sw("var(--gray-bg)", "never reached"),
        sw("var(--part)", "the reports can't say"), el("span", "", "B, A: before, after (● taken, ○ not taken, · never reached, ? can't say)"),
        el("span", "", "◆ mutants pinned to the arm, click to open"));
      box.appendChild(tl);
      drawTree(f, F, side, sub, function (ids) {
        return ids.map(function (id) { return mutById[id]; }).filter(function (m) {
          return m && !(m.outcome[side] === "survived" && hidden(m["class"][side]));
        });
      });
      return;
    }
    var legend = el("div", "legend");
    add(legend, sw("var(--cov)", "covered"), sw("var(--miss)", "not covered"), sw("var(--part)", "a branch never taken"),
      el("span", "", "B, A: before, after (● run, ◐ partial, ○ missed)"),
      sw("var(--green)", "green edge: new after"),
      el("span", "", covers ? "count: harness tests on the line, blue when one" : "count: not measured yet"),
      el("span", "", "◆ a line's mutants, click to open"));
    if (focus) add(legend, sw("var(--accent)", "blue edge: in the footprint, past load"));
    box.appendChild(legend);
    var cov = side === "before" ? bcov : acov;
    if (cov && cov.lines.hit === null) add(box, el("p", "note", "Only missed lines are marked " + side + ". The run left per-file numbers, not each line it ran."));
    if (F.source === null || F.source === undefined) add(box, el("p", "note", "The source of " + f.path + " isn't in the working repo."));

    var split = el("div", "split");
    var src = el("div", "src hljs");
    var aside = el("aside");
    add(split, src, aside);
    box.appendChild(split);

    var hl = codeLines(rel, rel, F.source);
    var rows = {}, missRows = [], mutRows = [];
    var mk = { cov: "●", part: "◐", miss: "○" };
    hl.lines.forEach(function (_, i) {
      var ln = i + 1;
      var sb = lineState(bcov, ln), sa = lineState(acov, ln);
      var shown = side === "before" ? sb : sa;
      var row = el("div", "ln");
      row.id = "L" + ln;
      if (shown) row.classList.add(shown);
      if ((sa === "cov" || sa === "part") && sb === "miss" && side === "after") row.classList.add("gain");
      var tests = lt[ln] || [];
      if (sa || sb) row.classList.add("st");
      if (tests.length === 1) row.classList.add("only");
      if (focusSet) {
        if (focusSet.has(ln)) row.classList.add("foot");
        else if (sa && !focusLoad.has(ln)) row.classList.add("dim");
      }
      var bm = el("span", "mk k-" + sb, mk[sb] || "");
      var am = el("span", "mk k-" + sa, mk[sa] || "");
      if (sb) bm.title = "before: " + sb;
      if (sa) am.title = "after: " + sa;
      var code = el("span", "lc");
      setCode(code, hl, i);
      add(row, el("span", "n", ln), bm, am, el("span", "tc", tests.length || ""), code);
      if (sa || sb) {
        row.title = !covers ? "Which tests run line " + ln + ": not measured yet"
          : tests.length ? tests.length + " harness test" + (tests.length > 1 ? "s run" : " runs") + " line " + ln + ": " +
            tests.slice(0, 6).map(function (k) { return TESTS[k].name; }).join(", ") + (tests.length > 6 ? ", ..." : "")
          : ((sa || sb) === "miss" ? "No run covers line " + ln : "Only the project's own tests run line " + ln);
        row.addEventListener("click", function () { select(ln); });
      }
      src.appendChild(row);
      rows[ln] = row;
      if (shown === "miss" && lineState(cov, ln - 1) !== "miss") missRows.push(row);
      var ms = shownMuts(ln);
      if (ms.length) {
        var grp = mutGroup(ms, side);
        src.appendChild(grp);
        if (ms.some(function (m) { return m.outcome[side] === "survived"; })) mutRows.push(grp);
      }
    });

    function cycle(list, btn) {
      var k = -1;
      btn.disabled = !list.length;
      btn.addEventListener("click", function () {
        if (!list.length) return;
        k = (k + 1) % list.length;
        list[k].scrollIntoView({ block: "center" });
        list[k].classList.add("sel");
        var it = list[k];
        setTimeout(function () { it.classList.remove("sel"); }, 900);
      });
    }
    cycle(missRows, nextMiss);
    cycle(mutRows, nextMut);

    var selected = null;
    function placeholder() {
      aside.replaceChildren();
      add(aside, el("h3", "", "Pick a line"),
        el("p", "note", "Click a line to see which harness tests run it, why a partial branch is partial, and its mutants."));
      if (focus) {
        var r = reach(focus, rel);
        add(aside, el("h3", "", "Footprint here"),
          el("p", "", focus.name + " runs " + r.lines + " lines in this file: " + r.load + " at load, " + r.beyond +
            " beyond, " + r.only + " that no other harness test runs."),
          link("Open the test", testHash(focus)));
      }
      if (F.mentions && F.mentions.length) {
        add(aside, el("h3", "", "Doc rows that name this file"));
        var ul = el("ul", "note");
        F.mentions.slice(0, 8).forEach(function (m) {
          var li = el("li");
          // The row's own line, in the source panel (cold-read panel 2: the link dropped it).
          add(li, link(m.doc + ".md:" + m.line, "#src/" + m.doc + ".md/L" + m.line), " ", mdPlain(m.text, 140));
          ul.appendChild(li);
        });
        aside.appendChild(ul);
      }
      aside.hidden = PHONE.matches;
    }
    function select(ln) {
      if (selected) selected.classList.remove("sel");
      selected = rows[ln];
      selected.classList.add("sel");
      setHash(fileHash(f) + "/" + side + "/L" + ln + (focus ? "/test/" + enc(focus.key) : ""));
      aside.replaceChildren();
      var close = el("button", "close", "Close");
      close.type = "button";
      close.addEventListener("click", function () { if (selected) selected.classList.remove("sel"); selected = null; placeholder(); });
      var sb = lineState(bcov, ln), sa = lineState(acov, ln);
      var words = { cov: "covered", part: "partly covered", miss: "not covered", "": "not a statement" };
      add(aside, close, el("h3", "", "Line " + ln),
        el("p", "", "Before: " + (bcov ? words[sb] : "not measured yet") + ". After: " + (acov ? words[sa] : "not measured yet") + "."));
      [["before", bcov], ["after", acov]].forEach(function (p) {
        var b = p[1] && p[1].branches && p[1].branches[String(ln)];
        if (!b || b.covered >= b.total) return;
        var txt = p[0] + ": " + b.covered + " of " + b.total + " branches taken";
        if (b.missed && b.missed.length) txt += ". Never taken: " + b.missed.map(function (to) {
          return to < 0 ? "the exit from the function" : "the jump to line " + to;
        }).join(", ");
        add(aside, el("p", "note", txt + "."));
      });
      if (!covers) {
        add(aside, el("h3", "", "Which tests run it"), notYet("Per-test lines", "covers"));
      } else {
        var tests = lt[ln] || [];
        add(aside, el("h3", "", tests.length ? tests.length + " harness test" + (tests.length > 1 ? "s" : "") + " run it" : "No harness test runs it"));
        if (!tests.length && (sa === "cov" || sa === "part")) add(aside, el("p", "note", "Only the project's own tests reach this line."));
        var ul = el("ul");
        tests.forEach(function (k) {
          var t = TESTS[k];
          add(ul, add(el("li"), link(t.name, testHash(t)), " ", kindBadge(t.kind), " ",
            link("footprint", fileHash(f) + "/" + side + "/L" + ln + "/test/" + enc(t.key), "note")));
        });
        aside.appendChild(ul);
        if (tests.length === 1) add(aside, el("p", "note", "Only this test runs the line. Drop it and the line goes dark."));
      }
      var all = byLine[ln] || [], ms = shownMuts(ln);
      if (all.length) add(aside, el("h3", "", all.length + " mutant" + (all.length === 1 ? "" : "s") +
        (all.length > ms.length ? ", " + (all.length - ms.length) + " hidden" : "")));
      ms.forEach(function (m) {
        add(aside, add(el("p"), "before ", outcomeBadge(m.outcome.before), ", after ", m.outcome.after ? outcomeBadge(m.outcome.after) : badge("not measured yet", "b-off"), " ",
          triageBadge(m.triage.after || m.triage.before)),
          el("pre", "", str(m.text)), mutantNote(m));
        var tr = m.triage.after || m.triage.before;
        if (tr) add(aside, el("p", "note", "Triage: " + str(tr.why)));
        if (m.killers && m.killers.length) {
          var kl = el("ul");
          m.killers.forEach(function (id) {
            var t = findTest(id);
            add(kl, add(el("li"), "killed by ", t ? link(t.name, testHash(t)) : el("span", "", id)));
          });
          aside.appendChild(kl);
        } else if (m.outcome.after === "killed" && !M("kills")) {
          aside.appendChild(notYet("Which test killed it", "kills"));
        }
      });
      aside.hidden = false;
    }
    placeholder();
    var target = sub.line ? rows[sub.line] : null;
    if (target) { select(sub.line); target.dataset.tour = "code-line"; target.scrollIntoView({ block: "center" }); }
    else if (focusSet) {
      var first = src.querySelector(".ln.foot");
      if (first) first.scrollIntoView({ block: "center" });
    } else window.scrollTo(0, 0);
  }

  function mutantNote(m) {
    var p = el("p", "note mono", str(m.operator) + ", " + str(m.id));
    p.dataset.mutant = str(m.id);
    return p;
  }

  // ---- the branch tree (testFramer-own.155) ----
  // Arms a function never took on one side: not taken, or never reached.
  function armsDark(fn, side) {
    var n = 0;
    function walk(ds) {
      (ds || []).forEach(function (d) {
        (d.arms || []).forEach(function (a) {
          var s = a.state && a.state[side];
          if (s === "not-taken" || s === "unreached") n++;
          walk(a.decisions);
        });
      });
    }
    if (fn.outline) walk(fn.outline.decisions);
    return n;
  }
  var ARM_MK = { taken: "●", "not-taken": "○", unreached: "·", unknown: "?", ran: "●", "never-ran": "·" };
  var ARM_WORD = { taken: "taken", "not-taken": "not taken", unreached: "never reached", unknown: "the reports can't say",
    ran: "ran", "never-ran": "never ran" };
  function stateMk(st, which) {
    var v = st ? st[which] : null;
    var m = el("span", "mk s-" + (v || "none"), v ? ARM_MK[v] || "?" : "–");
    m.title = which + ": " + (v ? ARM_WORD[v] || v : "not measured yet");
    return m;
  }
  // Checked decisions (checked.py, testFramer-6ew.1): a third state per arm
  // and condition. Taken says a test ran it. Checked says a test would fail
  // if it went the other way.
  // Checked splits into deliberate (an assert or raises check failed) and
  // incidental (only a crash or timeout), testFramer-6ew.3. A run from
  // before the split still says checked.
  var CK_MK = { deliberate: "◆", incidental: "◈", checked: "◆", unchecked: "◇", "not reached": "·",
    "not measured": "?" };
  var CK_WORD = { deliberate: "checked on purpose", incidental: "caught only by a crash", checked: "checked",
    unchecked: "run, never checked", "not reached": "no test reaches it", "not measured": "not measured" };
  function ckCaught(s) { return s === "deliberate" || s === "incidental" || s === "checked"; }
  function ckSide(side) { return side === "before" ? "before" : "after"; }
  function checkMk(ck, side) {
    if (!ck) return null;
    var s = ck[ckSide(side)];
    var m = el("span", "ck c-" + String(s || "none").replace(" ", "-"),
      (CK_MK[s] || "?") + " " + (CK_WORD[s] || "not measured"));
    var tip = ckSide(side) + ": " + (CK_WORD[s] || "not measured") + ". Reached by " + str(ck.reach) + " test" +
      (ck.reach === 1 ? "" : "s") + " (" + str(ck.reach_sut) + " by the project's tests, " + str(ck.reach_harness) + " by the new tests).";
    var by = ckSide(side) === "before" ? (ck.by_before || ck.by) : ck.by;
    var how = ckSide(side) === "before" ? (ck.how_before || ck.how) : ck.how;
    if (ckCaught(s) && by) tip += " Caught by: " + by + (how ? " (" + how + ")" : "") + ".";
    if ((ck.tests || []).length) tip += " Reached by: " + ck.tests.join(", ");
    m.title = tip;
    return m;
  }
  function checkedList(fn, side) {
    var c = fn.checked;
    if (!c || !(c.probes || []).length) return null;
    var sd = ckSide(side);
    var n = { deliberate: 0, incidental: 0, checked: 0, unchecked: 0, "not reached": 0, "not measured": 0 };
    c.probes.forEach(function (p) { n[p[sd]] = (n[p[sd]] || 0) + 1; });
    var d = el("details", "cklist");
    var caught = n.checked ? n.checked + " checked, " : "";
    if (n.deliberate || n.incidental) caught = n.deliberate + " checked on purpose, " + n.incidental + " caught only by a crash, ";
    add(d, add(el("summary"), "Checked decisions " + sd + ": " + caught + n.unchecked +
      " unchecked, " + n["not reached"] + " not reached" + (n["not measured"] ? ", " + n["not measured"] + " not measured" : "")));
    var ul = el("ul");
    c.probes.forEach(function (p) {
      var li = el("li", "c-" + String(p[sd]).replace(" ", "-"));
      var way = p.kind === "cond" ? (p.side === "T" ? "true" : "false") + " in " + p.node
        : p.node + " " + (p.side === "T" ? (p.node === "while" ? "body" : "true way") : "false way");
      add(li, el("span", "ck c-" + String(p[sd]).replace(" ", "-"), (CK_MK[p[sd]] || "?") + " " + (CK_WORD[p[sd]] || p[sd])),
        " L" + p.line + " ", el("code", "", str(p.text)), " " + way + ", " + (p.reach_sut + p.reach_harness) + " tests reach it" +
        (ckCaught(p[sd]) && (sd === "before" ? p.by_before : p.by_after) ? ", " + (sd === "before" ? p.by_before : p.by_after) +
          " fails" + ((sd === "before" ? p.how_before : p.how) ? " (" + (sd === "before" ? p.how_before : p.how) + ")" : "") : ""));
      ul.appendChild(li);
    });
    d.appendChild(ul);
    return d;
  }
  function fnCheckBadge(fn, side) {
    var c = fn.checked, sd = ckSide(side);
    if (!c || !c.fn) return null;
    var words = { zero: "returning a zero", none: "returning None", "const": "returning a constant" };
    var bad = Object.keys(c.fn).filter(function (k) { return c.fn[k] && c.fn[k][sd] === "unchecked"; });
    if (!bad.length) return null;
    var f = c.fn[bad[0]];
    return badge(words[bad[0]] + " passes " + f.reach + " test" + (f.reach === 1 ? "" : "s"), "b-bad",
      "Checked decisions " + sd + ": the function " + words[bad[0]] + " passed every test that ran it. " +
      (f.tests || []).join(", "));
  }
  // Per-line branch counts on lines lo..hi, for what the outline can't split.
  function lineMarkers(F, lo, hi, hashFor) {
    var out = el("span", "lmarks");
    var any = false;
    for (var n = lo; n <= hi; n++) {
      var parts = [];
      ["before", "after"].forEach(function (s) {
        var c = F.coverage[s], b = c && c.branches && c.branches[String(n)];
        if (b) parts.push(s + " " + b.covered + " of " + b.total);
      });
      if (!parts.length) continue;
      any = true;
      add(out, link("L" + n, hashFor(n)), " " + parts.join(", ") + " branches. ");
    }
    if (!any) add(out, "No branch counts on these lines.");
    return out;
  }
  function drawTree(f, F, side, sub, shown) {
    var st = F.structure || { by: null, note: null };
    var codeAt = function (n) { return fileHash(f) + "/" + side + "/L" + n; };
    var host = el("div", "btree");
    if (st.by) add(host, el("p", "note", "Outline from " + st.by + ". Each arm is marked from its own lines, else from the branch counts on its test line."));
    else add(host, el("p", "note", "No branch outline for this file: " + str(st.note || "not measured yet") +
      ". Each line's branch counts follow instead."));
    function decisionNode(d) {
      var li = el("li", "dnode k-" + d.kind);
      var row = el("div", "drow");
      add(row, stateMk(d.state, "before"), stateMk(d.state, "after"),
        link("L" + d.line, codeAt(d.line), "dline"), el("code", "dtext", str(d.text)),
        d.weak ? badge("per-line markers", "b-warn", str(d.weak)) : null);
      li.appendChild(row);
      var ms = shown(d.mutants || []);
      if (ms.length) li.appendChild(mutGroup(ms, side));
      if (d.weak) {
        var hi = d.kind === "switch" || d.kind === "try" ? d.end : d.head;
        li.appendChild(add(el("p", "note weak"), "The outline can't split this: " + str(d.weak) + ". ",
          lineMarkers(F, d.line, hi, codeAt)));
      }
      if ((d.arms || []).length) {
        var ul = el("ul", "arms");
        d.arms.forEach(function (a) {
          var s = a.state ? a.state[side] : null;
          var ali = el("li", "arm s-" + (s || "none"));
          var ar = el("div", "drow");
          add(ar, stateMk(a.state, "before"), stateMk(a.state, "after"),
            a.implicit ? el("span", "dline", "L" + a.at) : link("L" + a.at, codeAt(a.at), "dline"),
            el("span", "alabel" + (a.implicit ? " implicit" : ""), str(a.label)),
            el("span", "aword", side + ": " + (s ? ARM_WORD[s] || s : "not measured yet") +
              (a.via === "branches" ? ", from branch counts" : "")), checkMk(a.checked, side));
          ali.appendChild(ar);
          var am = shown(a.mutants || []);
          if (am.length) ali.appendChild(mutGroup(am, side));
          if ((a.decisions || []).length) {
            var sub2 = el("ul", "dtree");
            a.decisions.forEach(function (c) { sub2.appendChild(decisionNode(c)); });
            ali.appendChild(sub2);
          }
          ul.appendChild(ali);
        });
        li.appendChild(ul);
      }
      return li;
    }
    var target = null;
    (F.functions || []).forEach(function (fn) {
      var card = el("section", "card fncard");
      card.id = "fn-" + fn.line;
      var c = fn.lines[side];
      var dark = armsDark(fn, side);
      var h = el("h2");
      add(h, el("code", "", str(fn.name)), " ",
        el("span", "muted", "lines " + fn.line + "-" + fn.end + ", " + (c ? fmt(pct(c[0], c[1])) + " of " + c[1] + " lines " + side : "not measured yet")),
        " ", dark ? badge(dark + " arm" + (dark === 1 ? "" : "s") + " never taken", "b-bad") : null,
        " ", fnCheckBadge(fn, side));
      card.appendChild(h);
      if (!fn.outline) add(card, el("p", "note", "No outline for this function."), lineMarkers(F, fn.line, fn.end, codeAt));
      else {
        if (!fn.outline.decisions.length) add(card, el("p", "note", "No decisions: one path through."));
        var ul = el("ul", "dtree");
        fn.outline.decisions.forEach(function (d) { ul.appendChild(decisionNode(d)); });
        card.appendChild(ul);
        var loose = shown(fn.outline.mutants || []);
        if (loose.length) {
          add(card, el("p", "note", "Mutants on the function's straight-line code:"));
          card.appendChild(mutGroup(loose, side));
        }
      }
      var ckl = checkedList(fn, side);
      if (ckl) card.appendChild(ckl);
      if (sub.line && fn.line <= sub.line && sub.line <= fn.end) target = card;
      host.appendChild(card);
    });
    if (!(F.functions || []).length) {
      add(host, el("p", "note", "No function level for this file."));
      var lines = Object.keys((F.coverage[side] || {}).branches || {}).map(Number).sort(function (a, b) { return a - b; });
      if (lines.length) add(host, lineMarkers(F, lines[0], lines[lines.length - 1], codeAt));
    }
    box.appendChild(host);
    if (target) { target.classList.add("sel"); target.scrollIntoView({ block: "start" }); }
    else window.scrollTo(0, 0);
  }

  // A doc row's markdown as plain text: emphasis and code marks go, a link
  // keeps its text, and only a link to a viewer route stays a link. Never HTML.
  var VIEWER_ROUTE = /^(?:(?:viewer\/)?index\.html)?#((?:explore(?:\/[^\s"'<>]*)?)|[A-Za-z][\w-]*)$/;
  function mdStrip(t) {
    return t.replace(/`([^`]*)`/g, "$1").replace(/\*\*([^*]+)\*\*/g, "$1").replace(/(^|[^\w])__([^_\s](?:[^_]*[^_\s])?)__(?!\w)/g, "$1$2")
      .replace(/(^|[^\w*])\*([^*\s][^*]*)\*(?!\w)/g, "$1$2").replace(/(^|[^\w])_([^_\s][^_]*)_(?!\w)/g, "$1$2");
  }
  function mdPlain(text, max) {
    var s = str(text).trim().replace(/^(?:[-*+]|\d+\.)\s+/, "");
    // A table row, maybe cut short, reads as its cells. So does a link cut short.
    if (/^\|/.test(s)) s = s.replace(/^\||\|$/g, "").split("|").map(function (c) { return c.trim(); }).filter(Boolean).join(" · ");
    s = s.replace(/\[([^\]]*)\]\([^)]*$/, "$1").replace(/\[([^\]]*)$/, "$1");
    var frag = document.createDocumentFragment(), used = 0, re = /\[([^\]]*)\]\(((?:[^()\s]|\([^()\s]*\))*)\)/g, last = 0, m;
    function put(t) {
      if (used >= max) return;
      t = t.slice(0, max - used);
      used += t.length;
      frag.appendChild(refText(t));
    }
    while ((m = re.exec(s)) !== null) {
      put(mdStrip(s.slice(last, m.index)));
      var label = mdStrip(m[1]), r = VIEWER_ROUTE.exec(m[2]);
      if (used < max) {
        label = label.slice(0, max - used);
        used += label.length;
        frag.appendChild(r ? link(label, "#" + r[1]) : document.createTextNode(label));
      }
      last = re.lastIndex;
    }
    put(mdStrip(s.slice(last)));
    if (s.length && used >= max) frag.appendChild(document.createTextNode("..."));
    return frag;
  }

  // One collapsed row per line: "6 mutants: 4 survived, 2 killed", with the
  // worst survivor class. Open it for each mutant (testFramer-own.151).
  function mutGroup(ms, side) {
    var c = { survived: 0, killed: 0, "no-tests": 0, stale: 0, other: 0, none: 0 };
    ms.forEach(function (m) {
      var o = m.outcome[side];
      if (!o) c.none++;
      else if (o === "timeout") c.killed++;
      else if (c[o] !== undefined) c[o]++; else c.other++;
    });
    var parts = [];
    if (c.survived) parts.push(c.survived + " survived");
    if (c.killed) parts.push(c.killed + " killed");
    if (c["no-tests"]) parts.push(c["no-tests"] + " with no tests");
    if (c.stale) parts.push(c.stale + " stale");
    if (c.other) parts.push(c.other + " other");
    if (c.none) parts.push(c.none + " not run " + side);
    var worst = worstClass(ms, side);
    var d = el("details", "mutgrp " + (c.survived ? "o-survived" : c.killed ? "o-killed" : "o-no-tests"));
    var s = el("summary");
    add(s, el("span", "mtag", "◆ " + ms.length), el("span", "msum", ms.length + " mutant" + (ms.length === 1 ? "" : "s") + ": " + parts.join(", ")),
      worst ? badge(worst, worst === "behavior" ? "b-bad" : "b-off", "the worst survivor class on this line") : null);
    d.appendChild(s);
    ms.forEach(function (m) {
      var o = m.outcome[side] || "";
      var mr = el("div", "mut o-" + o);
      var body = el("span", "mbody");
      var otherSide = side === "after" ? "before" : "after";
      add(body, add(el("span"), otherSide + " ", m.outcome[otherSide] ? outcomeBadge(m.outcome[otherSide]) : badge("not measured yet", "b-off")),
        triageBadge(m.triage[side]), el("span", "note", str(m.operator)),
        add(el("span"), "mutated line ", el("code", "", str(m.text))));
      if (m.killers && m.killers.length) {
        var kb = el("span", "note");
        add(kb, "killed by ");
        m.killers.forEach(function (id, k) {
          var t = findTest(id);
          if (k) kb.appendChild(document.createTextNode(", "));
          kb.appendChild(t ? link(t.name, testHash(t)) : el("span", "", id));
        });
        body.appendChild(kb);
      }
      add(body, el("span", "note mono", str(m.id).split(".").pop()));
      add(mr, el("span", "mtag", o === "no-tests" ? "no tests" : o || "not run"), body);
      mr.title = str(m.id);
      // ask.js puts an Ask button on each element with data-mutant.
      mr.dataset.mutant = str(m.id);
      d.appendChild(mr);
    });
    return d;
  }

  // ---- view 3: tests ----
  function measuredCell(ok, text, key) {
    return ok ? td(text, "num") : add(td(null), badge("not measured yet", "b-off", WHEN[key]));
  }
  function renderTests() {
    frame("tests");
    add(box, el("h1", "", "What does each test do?"));
    if (!TESTS.length) {
      add(box, el("p", "lead", "No harness test is merged yet. Each one appears here after its merge, with its provenance block."));
      return;
    }
    add(box, el("p", "lead", TESTS.length + " harness tests, from " + (M("trace") ? "harness/trace.tsv" : "their own provenance blocks") +
      ". Click one for its provenance, footprint, kills and reruns."));
    add(box, el("p", "note", ENTRY_KEY));
    if (!M("trace")) box.appendChild(notYet("Lines, reruns and kills", "trace"));
    var t = table(["Test", "Layer", "Kind", "Drives", "Lines", "Only", "Reruns", "Kills"], [0, 0, 0, 0, 1, 1, 1, 1]);
    TESTS.forEach(function (tt) {
      var tr = el("tr");
      var c = td(null);
      add(c, add(el("div", "mono"), link(tt.name, testHash(tt))), el("div", "note", tt.file));
      add(tr, c, add(td(null), layerBadge(tt)), add(td(null), kindBadge(tt.kind)), td(tt.entries.concat(tt.stakes).join(", ") || tt.driver),
        measuredCell(tt.counts && tt.counts.lines !== "", tt.counts ? tt.counts.lines : "", "covers"),
        measuredCell(tt.counts && tt.counts.only !== "", tt.counts ? tt.counts.only : "", "covers"),
        measuredCell(!!tt.reruns, tt.reruns ? tt.reruns.passed + "/" + tt.reruns.run : "", "reruns"),
        measuredCell(!!tt.kills, tt.kills ? tt.kills.kills + " of " + tt.kills.run : "", "kills"));
      goRow(tr, testHash(tt));
      t.body.appendChild(tr);
    });
    t.wrap.classList.add("tests-table");
    box.appendChild(t.wrap);
    window.scrollTo(0, 0);
  }

  function entryById(id) { return D.expectations.filter(function (x) { return x.id === id; })[0]; }
  // entries.js turns each entry ID on the page into a reference with its
  // claim on hover. This line says what the kinds mean.
  var ENTRY_KEY = "An ID such as char-3 names an entry, one rule the docs or code imply, in expectations.md. dict is the user's own words, " +
    "doc the project's docs, inv an invariant, and char what the code does now, recorded by running it. " +
    "intent-<id> is the user's answer on whether that entry is what's meant. Hover an ID for its content, or click it to open the file.";
  function entryCard(id) {
    var e = entryById(id);
    var c = el("div", "claim");
    c.id = "entry-" + id;
    if (!e) { add(c, el("b", "", id), " ", el("span", "muted", "not in expectations.md")); return c; }
    add(c, el("b", "", e.id + " "), refText(e.claim), add(el("div", "muted"), "Source ", refText(str(e.source) || "?"), ". Confidence " + (str(e.confidence) || "?") + "."));
    if (e.stakes && e.stakes.length) {
      var s = el("div", "muted");
      add(s, "Stake: ");
      e.stakes.forEach(function (id2, i) { if (i) s.appendChild(document.createTextNode(", ")); s.appendChild(link(id2, stakeHash(id2))); });
      c.appendChild(s);
    }
    if (e.conflict) add(c, add(el("div", "muted"), badge("conflict", "b-bad"), " " + str(e.conflict)));
    if (e.open) add(c, add(el("div", "muted"), badge("open", "b-warn"), " " + str(e.open)));
    return c;
  }

  function renderTest(name, whole) {
    var t = findTest(name);
    if (!t) { renderTests(); return; }
    frame("tests");
    add(box, add(el("div", "crumbs"), link("Tests", "#explore/tests"), " / ", t.file), el("h1", "title-mono", t.name));

    var prov = el("div", "card");
    prov.dataset.tour = "test-why";
    var dl = el("dl", "prov");
    [["Why it exists (driver)", t.driver], ["Proves", t.proves], ["Expected result from (oracle)", t.expected_from || t.oracle]].forEach(function (p) {
      add(dl, el("dt", "", p[0]), el("dd", "", str(p[1]) || "missing"));
    });
    var ld = LAYERS[layerOf(t)];
    add(dl, el("dt", "", "Layer"), add(el("dd"), layerBadge(t), ld ? " tests " + ld[1] : ""));
    add(dl, el("dt", "", "Kind"), add(el("dd"), kindBadge(t.kind),
      t.kind === "characterization" ? " pins what the code does now, not what anyone said it should do" : "",
      t.kind_declared && t.kind_declared !== t.kind ? " (its file says " + t.kind_declared + ", but where its expected value comes from makes it " + t.kind + ")" : ""));
    if (t.stakes.length) {
      var sd = el("dd");
      t.stakes.forEach(function (s, i) { if (i) sd.appendChild(document.createTextNode(", ")); sd.appendChild(link(s, stakeHash(s))); });
      add(dl, el("dt", "", "Stakes"), sd);
    }
    add(prov, el("h2", "", "Why it exists"), dl);
    if (t.entries.length) add(prov, el("p", "note", ENTRY_KEY));
    if (t.entries.length) {
      add(prov, el("h2", "", "The expectations it checks"));
      t.entries.forEach(function (id) { prov.appendChild(entryCard(id)); });
    }
    box.appendChild(prov);

    var kills = el("div", "card");
    add(kills, el("h2", "", "Mutants it kills"));
    if (!t.kills) kills.appendChild(notYet("Kills", "kills"));
    else {
      // Each merge's kill matrix gives its new tests their own sample, so two
      // tests with one body can show 6 of 131 and 0 of 117 (testFramer-7qn).
      add(kills, el("p", "", t.kills.kills + " killed of a sample of " + t.kills.run + " mutants run against this test."),
        el("p", "note", "Each test runs against its own sample, so kill counts don't compare across tests."));
      if (t.kills.killed.length) {
        var kt = table(["Mutant", "File", "Line", "Mutation"], [0, 0, 1, 0]);
        t.kills.killed.forEach(function (id) {
          var w = (t.kills.where || {})[id], f = w ? findFile(w[0]) : null, tr = el("tr");
          add(tr, td(String(id).split(".").pop(), "mono"), td(w ? w[0] : "", "mono"), td(w ? w[1] : "", "num"),
            add(td(null), el("code", "", w ? str(w[2]) : "")));
          var cp = w ? codePath(w[0]) : null;
          if (cp && w[1] >= 1 && w[1] <= codeMap()[cp].lines) goRow(tr, codeHash(cp, null, +w[1], +w[1]));
          else if (f) goRow(tr, fileHash(f) + "/after/L" + w[1]);
          kt.body.appendChild(tr);
        });
        kills.appendChild(kt.wrap);
      } else add(kills, el("p", "note", "It failed on none of them, so its expected results catch none of the planted changes run against it."));
    }
    box.appendChild(kills);

    var foot = el("div", "card");
    var c = t.counts;
    add(foot, add(el("h2"), "Footprint ", c ? el("span", "muted", c.lines + " lines, " + c.branches + " branches, " + c.only + " only here (trace.tsv)") : null));
    if (!t.footprint) foot.appendChild(notYet("Footprint", "covers"));
    else {
      var tb = table(["Project file", "Lines", "At load", "Beyond", "Only here", ""], [0, 1, 1, 1, 1, 0]);
      var max = 1;
      var rowsData = Object.keys(t.footprint).filter(function (rel) { return FILEMAP[rel]; }).map(function (rel) {
        var r = reach(t, rel); max = Math.max(max, r.lines); return [rel, r];
      });
      rowsData.sort(function (a, b) { return b[1].beyond - a[1].beyond || b[1].lines - a[1].lines; });
      rowsData.forEach(function (p) {
        var r = p[1], tr = el("tr");
        var bar = el("div", "bar2");
        var i1 = el("i", "b-load"); i1.style.width = (100 * r.lines / max) + "%";
        var i2 = el("i", "b-reach"); i2.style.left = (100 * r.load / max) + "%"; i2.style.width = (100 * r.beyond / max) + "%";
        var i3 = el("i", "b-only"); i3.style.left = (100 * (r.lines - r.only) / max) + "%"; i3.style.width = (100 * r.only / max) + "%";
        add(bar, i1, i2, r.only ? i3 : null);
        var barCell = add(td(null, "hide-phone"), bar);
        barCell.style.minWidth = "120px";
        var f = FILEMAP[p[0]];
        add(tr, td(f.key, "mono"), td(r.lines, "num"), td(r.load, "num"), td(r.beyond, "num"), td(r.only, "num"), barCell);
        goRow(tr, fileHash(f) + "/after/test/" + enc(t.key));
        tb.body.appendChild(tr);
      });
      add(foot, tb.wrap, el("p", "note",
        "At load counts lines every test that touches the file runs, such as imports and defs. Gray is load, blue is reach, purple is lines no other harness test runs. Click a file to see the footprint in its source."));
    }
    box.appendChild(foot);

    var rr = el("div", "card");
    add(rr, add(el("h2"), "Reruns ", t.reruns ? el("span", "muted", t.reruns.passed + " of " + t.reruns.run + " passed at wrap") : null));
    if (!t.reruns) rr.appendChild(notYet("Reruns", "reruns"));
    else if (t.reruns.cases.length) {
      var tr2 = table(["Case", "Runs", "Passed", ""], [0, 1, 1, 0]);
      t.reruns.cases.forEach(function (cs) {
        var row = el("tr");
        add(row, td(cs.name, "mono"), td(cs.runs, "num"), td(cs.passed, "num"),
          add(td(null), +cs.xfail ? badge("expected failure", "b-red", "a strict xfail that pins a known bug") : null));
        tr2.body.appendChild(row);
      });
      rr.appendChild(tr2.wrap);
    }
    box.appendChild(rr);

    var sc = el("div", "card");
    var text = (D.harness_src || {})[t.file] || "";
    var hl = codeLines(t.file, t.file, text);
    var range = t.def || [1, hl.lines.length];
    var toggle = el("button", "", whole ? "Show the test only" : "Show the whole file");
    toggle.type = "button";
    toggle.addEventListener("click", function () { renderTest(name, !whole); });
    add(sc, add(el("h2"), "Source ", el("span", "muted mono", t.file + ":" + range[0] + "-" + range[1] + " ")), toggle);
    var code = el("div", "src hljs");
    var a = whole ? 1 : range[0], b = whole ? hl.lines.length : range[1];
    for (var k = a; k <= b; k++) {
      var row = el("div", "ln");
      if (whole && k >= range[0] && k <= range[1]) row.classList.add("hit");
      var lc = el("span", "lc");
      setCode(lc, hl, k - 1);
      add(row, el("span", "n", k), el("span", "mk"), el("span", "mk"), el("span", "tc"), lc);
      code.appendChild(row);
    }
    sc.appendChild(code);
    box.appendChild(sc);
    window.scrollTo(0, 0);
  }

  // ---- view 4: stakes ----
  // A stake's entries are those whose Stake: line names it. When no entry
  // has a Stake: line, an area falls back to entries whose Area: is one of
  // its files, and says the link is inferred.
  function renderStakes(target) {
    frame("stakes");
    var S = D.stakes;
    add(box, el("h1", "", "Is this stake covered?"));
    var anyStake = D.expectations.some(function (e) { return e.stakes && e.stakes.length; });
    var lead = el("p", "lead");
    add(lead, (S.user || []).length + " of the user's stakes and " + (S.areas || []).length + " ranked risk areas from recon. " +
      (anyStake ? "A stake is a behavior the user said matters most, and a risk area is code where a bug would cost most. Each rule recon found links to a stake by its Stake: line." : "A stake is a behavior the user said matters most, and a risk area is code where a bug would cost most. No rule recon found names a stake, so each area gathers its rules by file [claude]."));
    box.appendChild(lead);
    if (S.line) add(box, el("p", "note", "Recon's one-line summary of the stakes: " + S.line));
    if (!(S.user || []).length && !(S.areas || []).length) {
      add(box, el("p", "", S.recon ? "Recon's risk review named no ranked area, and .framer/stakes.md has no lines." :
        "Not measured yet. Recon's risk review writes the areas, and the user's lines go in .framer/stakes.md."));
      return;
    }
    var cards = {};
    var all = (S.user || []).map(function (s) { return { id: s.id, title: s.text, text: "", files: [], user: true }; })
      .concat((S.areas || []).map(function (a) { return { id: a.id, title: a.rank + ". " + a.title, text: a.text, files: a.files || [] }; }));
    all.forEach(function (st) {
      var card = el("div", "card stake");
      card.id = "stake-" + st.id.replace(" ", "-");
      add(card, add(el("h2"), badge(st.id, st.user ? "b-info" : "b-off"), " ", st.title, " ",
        el("span", "muted", st.user ? "[user]" : "[claude]")));
      if (st.text) add(card, add(el("p", "note"), refText(st.text)));
      var entries = D.expectations.filter(function (e) { return (e.stakes || []).indexOf(st.id) >= 0; });
      var inferred = false;
      if (!entries.length && !anyStake && st.files.length) {
        var set = new Set(st.files);
        entries = D.expectations.filter(function (e) { return e.area && set.has(e.area); });
        inferred = entries.length > 0;
      }
      var files = st.files.slice();
      entries.forEach(function (e) {
        var f = e.area && FILEMAP[e.area];
        if (f && files.indexOf(f.path) < 0) files.push(f.path);
      });
      var stmts = 0, b = 0, a = 0, surv = 0, beh = 0, hasB = false, hasA = false;
      var side = M("mutants_after") ? "after" : "before";
      files.forEach(function (rel) {
        var f = FILEMAP[rel]; if (!f) return;
        var n = fileNums(f);
        stmts += n.s;
        if (n.b !== null) { b += n.b; hasB = true; }
        if (n.a !== null) { a += n.a; hasA = true; }
        var mc = mutCounts(rel, side);
        surv += mc.survived; beh += mc.behavior;
      });
      if (files.length) {
        var fp = el("p");
        add(fp, "Lines ", el("b", "", (hasB ? fmt(pct(b, stmts)) : "not measured yet") + " before, " + (hasA ? fmt(pct(a, stmts)) : "not measured yet") + " after"),
          " of " + stmts + ". In " + (files.length === 1 ? "this file" : "these files") + " alone, " + surv + " mutants survived " + side + " a test that ran them" + (M("survivors_" + side) ? ", " + beh + " of them changing behavior" : "") + ". Files: ");
        files.forEach(function (rel, i) {
          if (i) fp.appendChild(document.createTextNode(", "));
          var f = FILEMAP[rel];
          fp.appendChild(f ? link(f.key, fileHash(f)) : el("span", "", rel));
        });
        card.appendChild(fp);
      }
      var backed = new Set();
      var direct = TESTS.filter(function (t) { return t.stakes.indexOf(st.id) >= 0; });
      if (entries.length) {
        add(card, el("h2", "", "Expectations about it, then their tests" + (inferred ? " " : "")), inferred ? el("p", "note", "No rule names this area, so these are the rules about its files [claude].") : null);
        var chain = el("div", "chain");
        entries.forEach(function (e) {
          var tests = TESTS.filter(function (t) { return t.entries.indexOf(e.id) >= 0; });
          var eb = el("div", "entry" + (tests.length ? "" : " none"));
          add(eb, el("b", "", e.id + " "), str(e.claim), " ", tests.length ? null : badge("no test", "b-bad"));
          if (tests.length) {
            var ul = el("ul", "tests");
            tests.forEach(function (t) {
              backed.add(t.key);
              var r = 0;
              files.forEach(function (rel) { if (t.footprint && t.footprint[rel]) r += reach(t, rel).beyond; });
              add(ul, add(el("li"), link(t.name, testHash(t)), " ",
                el("span", "note", t.footprint ? r + " lines past load in these files" : "footprint not measured yet")));
            });
            eb.appendChild(ul);
          }
          chain.appendChild(eb);
        });
        card.appendChild(chain);
      } else add(card, el("p", "note", "No expectation entry names this stake."));
      var named = direct.filter(function (t) { return !backed.has(t.key); });
      if (named.length) {
        add(card, el("h2", "", "Tests whose Driver names it"));
        var ul2 = el("ul");
        named.forEach(function (t) { backed.add(t.key); add(ul2, add(el("li"), link(t.name, testHash(t)), " ", el("span", "note", t.proves))); });
        card.appendChild(ul2);
      }
      if (!entries.length && !named.length) add(card, el("p", "", "No test checks this stake yet."));
      var others = TESTS.filter(function (t) {
        if (backed.has(t.key) || !t.footprint) return false;
        return files.some(function (rel) { return t.footprint[rel] && reach(t, rel).beyond > 0; });
      });
      if (others.length) {
        add(card, el("h2", "", "Other tests that reach these files"));
        var ul3 = el("ul");
        others.forEach(function (t) {
          var r = 0;
          files.forEach(function (rel) { if (t.footprint[rel]) r += reach(t, rel).beyond; });
          add(ul3, add(el("li"), link(t.name, testHash(t)), " ", el("span", "note", r + " lines past load, drives " + (t.entries.join(", ") || t.driver))));
        });
        card.appendChild(ul3);
      }
      cards[card.id] = card;
      box.appendChild(card);
    });
    var hit = target && cards["stake-" + target.replace(" ", "-")];
    if (hit) { hit.classList.add("sel"); hit.scrollIntoView({ block: "start" }); window.scrollBy(0, -document.querySelector("header.bar").offsetHeight - 8); }
    else window.scrollTo(0, 0);
  }

  // ---- the code view (testFramer-1mq.13) ----
  // One function with its real line numbers and the cited lines marked, so a
  // reader who clicks a name or a file:line anywhere lands on the code. It
  // reads tree.json's code map ([name, first, last] per function) and the
  // source from the file's chunk, or harness_src for a harness test file.
  //   #explore/code/<path>              the whole file
  //   #explore/code/<path>/<function>   the function, its first line marked
  //   #explore/code/<path>/L<a>[-L<b>]  the function that holds lines a to b, else a window
  var WINDOW = 8;
  function encPath(p) { return p.split("/").map(enc).join("/"); }
  function codeHash(path, fn, a, b) {
    return "#explore/code/" + encPath(path) + (fn ? "/" + enc(fn) : a ? "/L" + a + (b && b !== a ? "-L" + b : "") : "");
  }
  function codeMap() { return D.code || {}; }
  function codePath(name) {
    var C = codeMap();
    if (C[name]) return name;
    if (C["sut/" + name]) return "sut/" + name;
    var hits = Object.keys(C).filter(function (p) { return p.slice(-name.length - 1) === "/" + name; });
    return hits.length === 1 ? hits[0] : null;
  }
  function codeFn(path, name) {
    var fns = (codeMap()[path] || {}).functions || [];
    var hit = fns.filter(function (f) { return f[0] === name; })[0];
    if (hit) return hit;
    var stem = path.split("/").pop().replace(/\.[^.]*$/, "");
    var i = name.lastIndexOf(".");
    if (i > 0 && name.slice(0, i).split(".").pop() === stem) return codeFn(path, name.slice(i + 1));
    return null;
  }
  function enclosing(path, a, b) {
    var best = null;
    ((codeMap()[path] || {}).functions || []).forEach(function (f) {
      if (f[1] <= a && b <= f[2] && (!best || f[2] - f[1] < best[2] - best[1])) best = f;
    });
    return best;
  }
  // The route's parts: the path runs to the last segment, which is a
  // function or a line range, unless the whole route is a path.
  function parseCode(segs) {
    segs = segs.filter(function (s) { return s !== ""; });
    if (!segs.length) return null;
    var whole = segs.join("/");
    if (codeMap()[whole]) return { path: whole };
    var last = segs[segs.length - 1], path = segs.slice(0, -1).join("/");
    var m = /^L(\d+)(?:-L?(\d+))?$/.exec(last);
    if (m) return { path: path, a: +m[1], b: +(m[2] || m[1]) };
    return { path: path, fn: last };
  }
  // A one-line text with each file:line, "name L<n>" and "name()" the code
  // map can place made a code view link. Text only, never HTML.
  var REF = /(^|[^\w\/.-])((?:[\w.-]+\/)*[\w-][\w.-]*\.[A-Za-z]\w*):(\d+)(?:-(\d+))?(?!\d)|(^|[^\w.])([A-Za-z_][\w.]*\w) L(\d+)(?:-L?(\d+))?\b|(^|[^\w.])([A-Za-z_][\w.]*)\(\)/g;
  function refHash(m, context) {
    var C = codeMap(), p, a, b;
    if (m[2]) {
      p = codePath(m[2]); a = +m[3]; b = +(m[4] || m[3]);
      return p && a >= 1 && a <= b && b <= C[p].lines ? codeHash(p, null, a, b) : null;
    }
    if (m[6]) {
      a = +m[7]; b = +(m[8] || m[7]);
      p = codePath(m[6]);
      if (p) return a >= 1 && a <= b && b <= C[p].lines ? codeHash(p, null, a, b) : null;
      var hits = [];
      Object.keys(C).forEach(function (q) { var f = codeFn(q, m[6]); if (f && f[1] <= a && a <= f[2]) hits.push([q, f]); });
      if (hits.length > 1) {
        var near = hits.filter(function (h) { return context.indexOf(h[0]) >= 0 || context.indexOf(h[0].split("/").pop()) >= 0; });
        if (near.length) hits = near;
      }
      if (hits.length !== 1) return null;
      return a === hits[0][1][1] && b === a ? codeHash(hits[0][0], hits[0][1][0]) : codeHash(hits[0][0], null, a, b);
    }
    if (m[10]) {
      var cands = [];
      Object.keys(C).forEach(function (q) { if (C[q].kind === "sut") { var f = codeFn(q, m[10]); if (f) cands.push([q, f]); } });
      if (cands.length > 1) {
        var near2 = cands.filter(function (h) { return context.indexOf(h[0]) >= 0 || context.indexOf(h[0].split("/").pop()) >= 0; });
        if (near2.length) cands = near2;
      }
      if (cands.length > 1) {
        var top = cands.filter(function (h) { return h[1][0].indexOf(".") < 0; });
        if (top.length) cands = top;
      }
      return cands.length === 1 ? codeHash(cands[0][0], cands[0][1][0]) : null;
    }
    return null;
  }
  function refText(text) {
    var s = str(text), frag = document.createDocumentFragment(), last = 0, m;
    REF.lastIndex = 0;
    while ((m = REF.exec(s)) !== null) {
      var lead = m[1] || m[5] || m[9] || "", at = m.index + lead.length, word = m[0].slice(lead.length);
      var h = refHash(m, s);
      if (h) {
        frag.appendChild(document.createTextNode(s.slice(last, at)));
        frag.appendChild(link(word, h, "coderef"));
        last = m.index + m[0].length;
      }
      if (m[0].length === 0) REF.lastIndex++;
    }
    frag.appendChild(document.createTextNode(s.slice(last)));
    return frag;
  }

  function codeSource(path) {
    var f = FILEMAP[path];
    if (f) {
      var g = GOF[f.path];
      return chunk(g).then(function (c) { var F = c.byPath[f.path]; return F ? F.source : null; });
    }
    return Promise.resolve((D.harness_src || {})[path] || null);
  }
  function renderCode(segs) {
    frame("file");
    var r = parseCode(segs);
    var C = r && codeMap()[r.path];
    if (!C) {
      add(box, el("h1", "", "Code"), el("p", "lead", r && r.path ? "Explore holds no source for " + r.path + "." : "This link names no file."));
      fileList("Pick a file.");
      return;
    }
    add(box, el("p", "lead", "Loading " + r.path + "..."));
    var want = location.hash;
    codeSource(r.path).then(function (text) {
      if (location.hash !== want || !active()) return;
      frame("file");
      drawCode(r, C, text);
    }).catch(function (e) {
      stamp.textContent = String(e.message || e); stamp.className = "stamp err";
      RAW = null; load(true);
    });
  }
  function drawCode(r, C, text) {
    var path = r.path, f = FILEMAP[path], n = C.lines;
    var fn = null, lo = 1, hi = n, mark = null, title, sub;
    if (r.fn) {
      fn = codeFn(path, r.fn);
      if (!fn) {
        add(box, el("h1", "title-mono", r.fn), el("p", "lead", "No function named " + r.fn + " in " + path + ". Its functions:"));
        var ul = el("ul", "fnlist");
        C.functions.forEach(function (g) { add(ul, add(el("li"), link(g[0], codeHash(path, g[0])), el("span", "note", " lines " + g[1] + " to " + g[2]))); });
        box.appendChild(ul);
        return;
      }
      lo = fn[1]; hi = fn[2]; mark = [fn[1], fn[1]];
    } else if (r.a) {
      if (r.a < 1 || r.b < r.a || r.b > n) {
        add(box, el("h1", "", "Lines " + r.a + (r.b !== r.a ? " to " + r.b : "")), el("p", "lead", path + " has " + n + " lines, so the link points past its end."),
          link("See the whole file", codeHash(path)));
        return;
      }
      mark = [r.a, r.b];
      fn = enclosing(path, r.a, r.b);
      if (fn) { lo = fn[1]; hi = fn[2]; } else { lo = Math.max(1, r.a - WINDOW); hi = Math.min(n, r.b + WINDOW); }
    }
    var span = mark ? (mark[0] === mark[1] ? "line " + mark[0] : "lines " + mark[0] + " to " + mark[1]) : "";
    if (fn) { title = fn[0]; sub = path + ", lines " + fn[1] + " to " + fn[2]; }
    else if (mark) { title = mark[1] !== mark[0] ? "Lines " + mark[0] + " to " + mark[1] : "Line " + mark[0]; sub = path + ", outside any function, lines " + lo + " to " + hi + " shown"; }
    else { title = path.split("/").pop(); sub = path + ", " + n + " lines"; }

    var crumbs = el("div", "crumbs");
    var g = f ? GOF[f.path] : null;
    add(crumbs, link(str(D.project.name) || "Project", "#explore/map"), " / ", g ? link(g.name, groupHash(g)) : (C.kind === "harness" ? "harness" : ""),
      " / ", fn || mark ? link(path, codeHash(path)) : path);
    box.appendChild(crumbs);
    var h1 = el("h1", "title-mono", title);
    h1.tabIndex = -1;
    box.appendChild(h1);
    var lead = el("p", "lead codehead");
    add(lead, sub + ".", mark && fn && !r.fn ? " Marked: " + span + "." : "");
    box.appendChild(lead);
    var nav = el("p", "row codenav");
    if (fn || mark) add(nav, link("See the whole file", codeHash(path) , "badge b-info"));
    if (f) add(nav, link("Coverage and mutants for this file", fileHash(f) + "/after" + (mark ? "/L" + mark[0] : fn ? "/L" + fn[1] : ""), "badge b-off"));
    var t = C.kind === "harness" && fn ? findTest(path + "::" + fn[0]) || findTest(fn[0]) : null;
    if (t) add(nav, link("The test's provenance", testHash(t), "badge b-off"));
    box.appendChild(nav);
    if (text === null || text === undefined) { add(box, el("p", "note", "The source of " + path + " isn't in this snapshot.")); return; }

    var hl = codeLines(path, path, text);
    var src = el("div", "src hljs codeview");
    src.setAttribute("role", "region");
    src.setAttribute("aria-label", title + ", " + sub + (mark ? ", " + span + " marked" : ""));
    src.tabIndex = 0;
    var first = null;
    for (var ln = lo; ln <= hi; ln++) {
      var row = el("div", "ln");
      row.id = "L" + ln;
      var num = el("span", "n", ln);
      if (mark && ln >= mark[0] && ln <= mark[1]) {
        row.classList.add("hit");
        num.appendChild(el("span", "sr", " marked"));
        if (!first) { first = row; row.dataset.tour = "code-line"; }
      }
      var code = el("span", "lc");
      setCode(code, hl, ln - 1);
      add(row, num, code);
      src.appendChild(row);
    }
    box.appendChild(src);
    document.title = title + ", " + path + ", framer docs";
    // The page stays at its top, so the name and file show. The box scrolls
    // to put the first marked line a third of the way down.
    window.scrollTo(0, 0);
    h1.focus({ preventScroll: true });
    if (first) src.scrollTop = Math.max(0, first.offsetTop - src.clientHeight / 3);
  }

  // ---- routing ----
  function go(f, sub) {
    var h = fileHash(f) + "/" + (sub.side || "after");
    if (sub.view === "tree") h += "/tree";
    if (sub.line) h += "/L" + sub.line;
    if (sub.test) h += "/test/" + enc(sub.test);
    location.hash = h;
  }
  function parts() {
    return location.hash.replace(/^#/, "").split("/").map(function (p) {
      try { return decodeURIComponent(p); } catch (e) { return p; }
    });
  }
  function active() { return parts()[0] === "explore"; }
  var MODES = ["before", "after", "gain"];

  function route() {
    if (!active()) { box.hidden = true; return; }
    box.hidden = false;
    if (doc) doc.hidden = true;
    document.title = "Explore, framer docs";
    if (!D) { load(); return; }
    var p = parts();
    var v = p[1] || "map";
    if (v === "file") {
      var sub = {}, name = [], i = 2;
      for (; i < p.length; i++) {
        if (p[i] === "before" || p[i] === "after" || p[i] === "tree" || /^L\d+$/.test(p[i]) || p[i] === "test") break;
        name.push(p[i]);
      }
      for (; i < p.length; i++) {
        if (p[i] === "before" || p[i] === "after") sub.side = p[i];
        else if (p[i] === "tree") sub.view = "tree";
        else if (/^L\d+$/.test(p[i])) sub.line = +p[i].slice(1);
        else if (p[i] === "test") { sub.test = p.slice(i + 1).join("/"); break; }
      }
      renderFile(name.join("/"), sub);
    } else if (v === "group") {
      // A group id may hold slashes, such as a JS directory.
      var rest = p.slice(2), mode = MODES.indexOf(rest[rest.length - 1]) >= 0 ? rest.pop() : null;
      var g = GBYID[rest.join("/")];
      if (g) renderMap(mode, g); else renderMap(mode, null);
    } else if (v === "code") renderCode(p.slice(2));
    else if (v === "tests") renderTests();
    else if (v === "test") renderTest(p.slice(2).join("/"), false);
    else if (v === "stakes" || v === "stake") renderStakes((p[2] || "").replace("-", " "));
    else renderMap(p[2], null);
  }

  function noData(msg) {
    box.replaceChildren(el("h1", "", "Explore"), el("p", "lead", msg));
    stamp.textContent = "no explore data";
    stamp.className = "stamp";
  }

  var loading = false;
  function load(quiet) {
    if (loading) return Promise.resolve();
    loading = true;
    return fetch(DATA_URL, { cache: "no-store" }).then(function (r) {
      if (r.status === 404) return null;
      if (!r.ok) throw new Error("explore/tree.json: HTTP " + r.status);
      return r.text();
    }).then(function (text) {
      if (text === null) {
        D = null; RAW = null;
        if (active()) noData("Explore data isn't written yet. explore.py writes it when recon goes final, then after each merge and at wrap.");
        return;
      }
      if (text === RAW) return;
      var data = JSON.parse(text);
      var first = D === null;
      RAW = text;
      D = data;
      index();
      if (!active()) return;
      var y = window.scrollY;
      stamp.textContent = document.documentElement.hasAttribute("data-snapshot") ? "" :
        (first ? "explore loaded " : "explore updated ") + new Date().toLocaleTimeString();
      stamp.className = "stamp" + (first ? "" : " flash");
      route();
      if (!first && quiet) window.scrollTo(0, y);
    }).catch(function (e) {
      if (active()) { stamp.textContent = String(e.message || e); stamp.className = "stamp err"; }
    }).finally(function () { loading = false; });
  }

  // Glossary hovers (testFramer-1mq.12): the first use of each term in each
  // block gets its definition from tree.json's terms, through viewer.js.
  // Each block is marked once, so a later redraw inside it adds no more.
  var markedBlocks = new WeakSet();
  var termObs = new MutationObserver(function () { requestAnimationFrame(markView); });
  function markView() {
    if (!D || !D.terms || !window.framerMarkTerms) return;
    var terms = {};
    Object.keys(D.terms).forEach(function (k) { terms[k.toLowerCase()] = D.terms[k]; });
    Array.prototype.forEach.call(box.children, function (b) {
      if (markedBlocks.has(b) || b.tagName === "NAV") return;
      markedBlocks.add(b);
      window.framerMarkTerms(b, terms, true);
    });
    termObs.takeRecords();
  }
  termObs.observe(box, { childList: true });

  window.addEventListener("hashchange", route);
  // A static export (testFramer-1mq.3) never changes, so it isn't polled.
  if (!document.documentElement.hasAttribute("data-snapshot")) {
    setInterval(function () { if (!document.hidden && active()) load(true); }, POLL_MS);
  }
  route();
})();
