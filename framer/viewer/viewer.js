// Renders .framer/RECON.md, BUILD.md and PRESENT.md as tabs and redraws
// the open tab when its file changes. The page lives in .framer/viewer/, so
// the docs sit one directory up. The docs quote SUT text, so raw HTML
// in them must never render. markdown-it runs with html:false, Mermaid with
// securityLevel 'strict', and this file builds DOM only from markdown-it's
// output, highlight.js's escaped output or text.
//
// Detail on demand, from plain markdown the agents write:
// - Row notes. A bullet list right after a table, one item per row. Each item
//   starts with the row's key cell in bold plus a colon, like
//   "- **Stand-up:** What the row doesn't say." The whole item expands in
//   place under the row on click. Rows get no hover, since a hover line
//   only restated the row.
// - Terms. A "## Terms" section holding "- **term:** meaning." items. Each
//   use of a term in the doc gets the meaning as a hover.
//
// Live run state, on the same poll:
// - The bar under the tabs reads ../progress.json, which framer.sh writes on
//   every status update. It turns amber when the file is over STALE_S old.
// - Until RECON.md exists, the RECON tab shows a draft built from the lane
//   files in ../recon/. Lane files are agent output that quotes the SUT, so
//   the draft builds DOM from text only.
//
// A static export (framer.sh export, testFramer-1mq.3) marks <html> with
// data-snapshot. Then nothing polls, the bar stays hidden, and a line under
// the tabs says it's a snapshot, with the run's date and SUT commit.
//
// The Explore tab lives in explore.js. A hash that starts with #explore is
// its, so this file hides the doc and stops redrawing it. A doc link to
// viewer/index.html#explore/... opens that view in place.
(function () {
  "use strict";

  var DOCS = ["RECON", "BUILD", "PRESENT"];
  // The directory that holds the docs.
  var DOCDIR = new URL("../", location.href);
  // When each doc first appears, for a doc not written yet.
  var WHEN = {
    RECON: "when recon goes final",
    BUILD: "when the user approves the plan, and after every merge",
    PRESENT: "at wrap"
  };
  var POLL_MS = 3000;
  var SNAPSHOT = document.documentElement.hasAttribute("data-snapshot");
  // A run whose progress.json is older than this reads as stalled.
  var STALE_S = 180;
  // The nine recon lanes, in the order the draft lists them. The mutation
  // run and the slow run aren't among the nine. Each gets its own row, the
  // slow run's only once its file exists.
  var LANES = ["shape", "map", "standup", "tests", "surface", "tools", "coverage", "stakes", "docs"];

  // Each status word maps to a badge color class.
  var STATUS = {
    passed: "good", done: "good", tested: "good", accepted: "good", picked: "good", answer: "good", say: "good", fixed: "good",
    failed: "bad",
    decide: "warn", risk: "warn", must: "warn", reworked: "warn", unfinished: "warn",
    found: "info", planned: "info", pending: "info", stake: "info", "in cut": "info", open: "info", default: "info", reserve: "info",
    skipped: "off", dropped: "off", "not cut": "off", ignore: "off",
    red: "red"
  };

  // File extension to highlight.js language, for the source panel.
  var LANG = {
    py: "python", sh: "bash", bash: "bash", json: "json", sql: "sql", toml: "ini", ini: "ini", cfg: "ini",
    yml: "yaml", yaml: "yaml", js: "javascript", ts: "typescript", css: "css", html: "xml", xml: "xml",
    md: "markdown", diff: "diff", go: "go", rs: "rust", rb: "ruby", java: "java", c: "c", h: "c",
    log: "plaintext", txt: "plaintext"
  };

  var dark = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches;

  var md = window.markdownit({
    html: false,
    linkify: false,
    typographer: false,
    highlight: function (str, lang) {
      if (lang && lang !== "mermaid" && window.hljs && hljs.getLanguage(lang)) {
        try { return hljs.highlight(str, { language: lang, ignoreIllegals: true }).value; } catch (e) { /* fall through */ }
      }
      return "";
    }
  });
  // Tag each block with its source lines, so the side panel can find the
  // block that holds a file:line target in a formatted .md file.
  md.core.ruler.push("src_lines", function (state) {
    state.tokens.forEach(function (t) {
      if (t.map && t.nesting >= 0) {
        t.attrSet("data-src-line", String(t.map[0] + 1));
        t.attrSet("data-src-end", String(t.map[1]));
      }
    });
  });

  mermaid.initialize({
    startOnLoad: false,
    securityLevel: "strict",
    theme: dark ? "dark" : "default",
    flowchart: { htmlLabels: false },
    gantt: { useWidth: 1000 }
  });

  var state = {
    current: null,
    text: {},          // doc name -> last text rendered
    svg: {},           // mermaid source -> rendered svg (or error string)
    closed: {},        // doc name -> {section id: true} for sections the user closed
    rows: {},          // doc name -> {row key: true} for rows the user expanded
    seq: 0
  };

  var main = document.getElementById("doc");
  var stamp = document.getElementById("stamp");

  function slug(text) {
    return text.trim().toLowerCase().replace(/[^\w\- ]+/g, "").replace(/ /g, "-");
  }

  function norm(text) {
    return text.replace(/\s+/g, " ").trim().toLowerCase();
  }

  // ---- tables, badges, row notes ----

  function badgeTables(root) {
    root.querySelectorAll("table").forEach(function (table) {
      var wrap = document.createElement("div");
      wrap.className = "table-wrap";
      table.parentNode.insertBefore(wrap, table);
      wrap.appendChild(table);

      var head = table.querySelector("thead th");
      if (!head || head.textContent.trim().toLowerCase() !== "status") return;
      table.querySelectorAll("tbody tr").forEach(function (tr) {
        var cell = tr.cells[0];
        var strong = cell && cell.querySelector("strong");
        if (!strong) return;
        var word = strong.textContent.trim().toLowerCase();
        var kind = STATUS[word];
        if (!kind) return;
        strong.classList.add("badge", "b-" + kind);
        if (kind === "bad") tr.classList.add("st-bad");
        if (word === "decide" || word === "risk") tr.classList.add("st-warn");
      });
    });
  }

  // A labeled item starts with its label in bold plus a colon, the colon
  // inside or just after the bold. A loose list wraps the lead in <p>, a
  // tight one doesn't. Returns {label, lead, strong} or null.
  function labeled(li) {
    var lead = li.firstElementChild && li.firstElementChild.tagName === "P" ? li.firstElementChild : li;
    var strong = lead.firstChild;
    if (!strong || strong.nodeName !== "STRONG") return null;
    var label = strong.textContent;
    var after = strong.nextSibling;
    if (/:\s*$/.test(label)) return { label: label.replace(/:\s*$/, ""), lead: lead, strong: strong };
    if (after && after.nodeType === 3 && /^:/.test(after.textContent)) return { label: label, lead: lead, strong: strong };
    return null;
  }

  // Strip the label and its colon.
  function dropLabel(item) {
    var after = item.strong.nextSibling;
    item.strong.remove();
    if (after && after.nodeType === 3) after.textContent = after.textContent.replace(/^:?\s*/, "");
  }

  function keyColumn(table) {
    var ths = table.querySelectorAll("thead th");
    for (var i = 0; i < ths.length; i++) {
      if (ths[i].textContent.trim().toLowerCase() !== "status") return i;
    }
    return 0;
  }

  function rowNotes(root, name) {
    var open = state.rows[name] = state.rows[name] || {};
    root.querySelectorAll(".table-wrap").forEach(function (wrap) {
      var list = wrap.nextElementSibling;
      if (!list || list.tagName !== "UL") return;
      var table = wrap.querySelector("table");
      var col = keyColumn(table);
      var width = table.querySelectorAll("thead th").length;
      // The label names a row by its key cell, the first non-Status column.
      // Any other cell's exact text also works, if no key cell has it.
      var byKey = {}, byCell = {};
      table.querySelectorAll("tbody tr").forEach(function (tr) {
        Array.prototype.forEach.call(tr.cells, function (cell, i) {
          var k = norm(cell.textContent);
          if (i === col) { if (!byKey[k]) byKey[k] = tr; }
          else if (!byCell[k]) byCell[k] = tr;
        });
      });
      Array.prototype.slice.call(list.children).forEach(function (li) {
        var item = labeled(li);
        if (!item) return;
        var key = norm(item.label);
        var tr = byKey[key] || byCell[key];
        if (!tr || tr.classList.contains("has-note")) return;
        dropLabel(item);
        var rowKey = slug(norm(table.querySelector("thead").textContent)) + "/" + key;

        var detail = document.createElement("tr");
        detail.className = "row-detail";
        var td = document.createElement("td");
        td.colSpan = width;
        var box = document.createElement("div");
        box.className = "note";
        if (item.lead === li) {
          // Tight list: gather the lead's inline nodes into a paragraph.
          var lead = document.createElement("p");
          while (li.firstChild && !(li.firstChild.nodeType === 1 && /^(UL|OL|P|PRE|TABLE|BLOCKQUOTE)$/.test(li.firstChild.tagName))) {
            lead.appendChild(li.firstChild);
          }
          box.appendChild(lead);
        }
        while (li.firstChild) box.appendChild(li.firstChild);
        td.appendChild(box);
        detail.appendChild(td);
        detail.hidden = !open[rowKey];
        tr.after(detail);
        li.remove();

        tr.classList.add("has-note");
        tr.tabIndex = 0;
        tr.setAttribute("aria-expanded", detail.hidden ? "false" : "true");
        tr.dataset.rowKey = rowKey;
      });
      if (!list.children.length) list.remove();
    });
  }

  function toggleRow(tr) {
    var detail = tr.nextElementSibling;
    if (!detail || !detail.classList.contains("row-detail")) return;
    detail.hidden = !detail.hidden;
    tr.setAttribute("aria-expanded", detail.hidden ? "false" : "true");
    var open = state.rows[state.current] = state.rows[state.current] || {};
    if (detail.hidden) delete open[tr.dataset.rowKey]; else open[tr.dataset.rowKey] = true;
  }

  // ---- terms ----

  function readTerms(root) {
    var terms = {};
    var heads = root.querySelectorAll("h2");
    for (var i = 0; i < heads.length; i++) {
      if (norm(heads[i].textContent) !== "terms") continue;
      var list = heads[i].nextElementSibling;
      if (!list || list.tagName !== "UL") continue;
      list.classList.add("terms");
      Array.prototype.forEach.call(list.children, function (li) {
        var item = labeled(li);
        if (!item || !item.label.trim()) return;
        var text = li.textContent.slice(item.strong.textContent.length).replace(/^:?\s*/, "").trim();
        terms[item.label.trim().toLowerCase()] = text;
      });
    }
    return terms;
  }

  function escapeRe(s) { return s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"); }

  // Status words ("status word: ..." in the glossary) hover on their badges
  // only. Marked in running text, "read" or "open" would hover everywhere.
  function splitStatus(terms) {
    var status = {}, words = {};
    Object.keys(terms).forEach(function (k) {
      if (/^status word:/i.test(terms[k])) status[k] = terms[k].replace(/^status word:\s*/i, "Status: ");
      else words[k] = terms[k];
    });
    return { status: status, words: words };
  }

  function markTerms(root, given, whole) {
    var split = splitStatus(given || readTerms(root));
    root.querySelectorAll(".badge").forEach(function (b) {
      var t = split.status[b.textContent.trim().toLowerCase()];
      if (!t || b.dataset.tip) return;
      b.classList.add("term");
      b.tabIndex = 0;
      b.dataset.tip = t;
    });
    var terms = split.words;
    var words = Object.keys(terms).sort(function (a, b) { return b.length - a.length; });
    if (!words.length) return;
    var re = new RegExp(words.map(function (w) {
      // A prefix term (char-, T+) followed by a digit is an id such as
      // char-2, not the term, so it keeps its link (cold-read panel 2).
      var tail = /\w$/.test(w) ? "(?![\\w-])" : "(?!\\d)";
      return "(?<![\\w-])" + escapeRe(w) + tail;
    }).join("|"), "gi");
    // Mark the first use of each term per section, and per expanded row
    // note, outside code and links, so the page doesn't fill with underlines.
    var seen = {};
    var noteSeen = new WeakMap();
    var hits = [];
    Array.prototype.forEach.call(whole ? [root] : root.children, function (block) {
      if (block.tagName === "H2") { seen = {}; return; }
      var walker = document.createTreeWalker(block, NodeFilter.SHOW_TEXT, {
        acceptNode: function (n) {
          if (n.parentNode.closest("pre, code, a, .badge, .term, ul.terms, h1, button, input, select, textarea")) {
            return NodeFilter.FILTER_REJECT;
          }
          return NodeFilter.FILTER_ACCEPT;
        }
      });
      while (walker.nextNode()) {
        var node = walker.currentNode;
        var note = node.parentNode.closest(".row-detail");
        if (note && !noteSeen.has(note)) noteSeen.set(note, {});
        var used = note ? noteSeen.get(note) : seen;
        var found = [];
        re.lastIndex = 0;
        var m;
        while ((m = re.exec(node.data))) {
          var k = m[0].toLowerCase();
          if (used[k]) continue;
          used[k] = true;
          found.push({ at: m.index, text: m[0] });
        }
        if (found.length) hits.push({ node: node, found: found });
      }
    });
    hits.forEach(function (hit) {
      var frag = document.createDocumentFragment();
      var text = hit.node.data;
      var last = 0;
      hit.found.forEach(function (f) {
        if (f.at > last) frag.appendChild(document.createTextNode(text.slice(last, f.at)));
        var span = document.createElement("span");
        span.className = "term";
        span.tabIndex = 0;
        span.textContent = f.text;
        span.dataset.tip = terms[f.text.toLowerCase()];
        frag.appendChild(span);
        last = f.at + f.text.length;
      });
      if (last < text.length) frag.appendChild(document.createTextNode(text.slice(last)));
      hit.node.replaceWith(frag);
    });
  }

  // Explore marks its views with the same hovers, from the glossary in tree.json.
  window.framerMarkTerms = markTerms;

  // ---- tooltip ----

  var tip = document.createElement("div");
  tip.id = "tip";
  tip.setAttribute("role", "tooltip");
  tip.hidden = true;
  document.body.appendChild(tip);
  var tipFor = null;

  function showTip(el) {
    if (!el || !el.dataset.tip) return;
    tipFor = el;
    tip.textContent = el.dataset.tip;
    tip.hidden = false;
    var r = el.getBoundingClientRect();
    var w = tip.offsetWidth, h = tip.offsetHeight;
    var x = Math.min(Math.max(8, r.left), window.innerWidth - w - 8);
    var y = r.bottom + 6;
    if (y + h > window.innerHeight - 8) y = r.top - h - 6;
    tip.style.left = x + "px";
    tip.style.top = Math.max(8, y) + "px";
  }

  function hideTip() { tip.hidden = true; tipFor = null; }

  function tipTarget(node) {
    // Only terms carry a hover.
    return (node && node.closest && node.closest(".term[data-tip]")) || null;
  }

  document.addEventListener("mouseover", function (e) {
    var el = tipTarget(e.target);
    if (el === tipFor) return;
    if (el) showTip(el); else hideTip();
  });
  document.addEventListener("focusin", function (e) {
    var el = tipTarget(e.target);
    if (el) showTip(el); else hideTip();
  });
  window.addEventListener("scroll", hideTip, true);

  // ---- diagrams ----

  function mermaidSvg(src) {
    if (state.svg[src] !== undefined) return Promise.resolve(state.svg[src]);
    var id = "mmd-" + (++state.seq);
    return mermaid.render(id, src).then(function (out) {
      state.svg[src] = { svg: out.svg };
      return state.svg[src];
    }, function (err) {
      var stray = document.getElementById("d" + id);
      if (stray) stray.remove();
      state.svg[src] = { error: String(err && err.message || err) };
      return state.svg[src];
    });
  }

  function diagrams(root) {
    var blocks = root.querySelectorAll("pre > code.language-mermaid");
    var jobs = [];
    blocks.forEach(function (code) {
      var src = code.textContent;
      var pre = code.parentNode;
      var box = document.createElement("div");
      box.className = "diagram";
      var fig = document.createElement("div");
      box.appendChild(fig);
      var more = document.createElement("details");
      var sum = document.createElement("summary");
      sum.textContent = "diagram source";
      more.appendChild(sum);
      more.appendChild(pre.cloneNode(true));
      box.appendChild(more);
      pre.replaceWith(box);
      jobs.push(mermaidSvg(src).then(function (r) {
        if (r.svg) {
          // Mermaid's strict mode runs its output through DOMPurify first.
          fig.innerHTML = r.svg;
        } else {
          var p = document.createElement("p");
          p.className = "err";
          p.textContent = "Mermaid could not draw this: " + r.error;
          fig.appendChild(p);
          more.open = true;
        }
      }));
    });
    return Promise.all(jobs);
  }

  function sectionize(name, root) {
    var out = document.createDocumentFragment();
    var glance = document.createElement("section");
    glance.className = "glance";
    var current = glance;
    var kids = Array.prototype.slice.call(root.childNodes);
    kids.forEach(function (node) {
      if (node.nodeName === "H1") { out.appendChild(node); return; }
      if (node.nodeName === "H2") {
        var id = slug(node.textContent);
        var det = document.createElement("details");
        det.className = "section";
        det.id = id;
        // A guided tour stop points at a doc section as <doc>/<id> (testFramer-9hl).
        det.dataset.tour = name + "/" + id;
        det.open = !(state.closed[name] || {})[id];
        det.addEventListener("toggle", function () {
          var c = state.closed[name] = state.closed[name] || {};
          if (det.open) delete c[id]; else c[id] = true;
        });
        var sum = document.createElement("summary");
        sum.textContent = node.textContent;
        det.appendChild(sum);
        out.appendChild(det);
        current = det;
        return;
      }
      current.appendChild(node);
    });
    var h1 = out.querySelector("h1");
    if (h1) h1.after(glance); else out.insertBefore(glance, out.firstChild);
    return out;
  }

  // ---- links ----

  // base is the URL of the file the links sit in.
  function wireLinks(root, base) {
    root.querySelectorAll("a[href]").forEach(function (a) {
      var href = a.getAttribute("href");
      if (href.charAt(0) === "#") {
        a.dataset.anchor = href.slice(1);
        return;
      }
      var url = new URL(href, base);
      if (url.origin !== location.origin) { a.target = "_blank"; a.rel = "noopener"; return; }
      if (/^#explore(\/|$)/.test(url.hash) && (url.pathname === location.pathname ||
          url.pathname === DOCDIR.pathname + "viewer/index.html" || url.pathname === DOCDIR.pathname + "viewer/")) {
        a.href = url.hash;
        a.dataset.explore = url.hash.slice(1);
        return;
      }
      var file = url.pathname.split("/").pop().replace(/\.md$/, "");
      var here = DOCDIR.pathname;
      if (DOCS.indexOf(file) >= 0 && url.pathname === here + file + ".md") {
        a.dataset.doc = file;
        a.dataset.anchor = url.hash.slice(1);
        a.href = "#" + file + (url.hash ? "/" + url.hash.slice(1) : "");
        return;
      }
      a.dataset.source = url.pathname;
      a.dataset.line = (url.hash.match(/^#L(\d+(?:-L?\d+)?)$/) || [])[1] || "";
      a.dataset.anchor = a.dataset.line ? "" : url.hash.slice(1);
      a.href = url.pathname + url.hash;
    });
  }

  function render(name, text) {
    var holder = document.createElement("div");
    // html:false, so any HTML in the doc comes out as escaped text.
    holder.innerHTML = md.render(text);
    // Subsections take anchors too. The ## sections get theirs in sectionize.
    holder.querySelectorAll("h3, h4").forEach(function (h) { h.id = slug(h.textContent); });
    badgeTables(holder);
    rowNotes(holder, name);
    markTerms(holder);
    wireLinks(holder, new URL(name + ".md", DOCDIR));
    var waits = diagrams(holder);
    var frag = sectionize(name, holder);
    var wrapper = document.createElement("div");
    wrapper.appendChild(frag);
    return waits.then(function () { return wrapper; });
  }

  // A doc not written yet reads as a one-line page saying when it appears.
  // A leading HTML comment is dropped, since html:false would show it.
  // It resolves to {key, text} or, for RECON before it's written and once a
  // lane file exists, {key, draft}. key changes when the page should redraw.
  function fetchDoc(name) {
    return fetch(new URL(name + ".md", DOCDIR), { cache: "no-store" }).then(function (r) {
      if (r.status === 404 && SNAPSHOT) {
        return { text: "# " + name + "\n\nThis snapshot has no " + name + ".md. The run didn't write it.\n" };
      }
      if (r.status === 404) {
        var missing = { text: "# " + name + "\n\n" + name + ".md isn't written yet. It appears " + WHEN[name] + ".\n" };
        if (name !== "RECON") return missing;
        return fetchLanes().then(function (lanes) {
          return lanes ? { draft: lanes, key: "draft:" + JSON.stringify(lanes) } : missing;
        });
      }
      if (!r.ok) throw new Error(name + ".md: HTTP " + r.status);
      return r.text().then(function (text) { return { text: text.replace(/^\s*<!--[\s\S]*?-->\s*/, "") }; });
    }).then(function (doc) {
      if (doc.key === undefined) doc.key = doc.text;
      return doc;
    });
  }

  // ---- draft RECON ----

  // Each lane file's header fields, or null when no lane file exists yet.
  function fetchLanes() {
    var names = LANES.concat(["mutation", "slow"]);
    return Promise.all(names.map(function (lane) {
      return fetch(new URL("recon/" + lane + ".md", DOCDIR), { cache: "no-store" }).then(function (r) {
        return r.ok ? r.text() : null;
      }, function () { return null; }).then(function (text) {
        var f = text === null ? null : laneFields(text);
        return { lane: lane, file: text !== null, status: f && f.STATUS || "", updated: f && f.UPDATED || "", line: f && f.LINE || "" };
      });
    })).then(function (lanes) {
      lanes = lanes.filter(function (l) { return l.lane !== "slow" || l.file; });
      return lanes.some(function (l) { return l.file; }) ? lanes : null;
    });
  }

  // The first STATUS, UPDATED and LINE above the --- that ends the header.
  function laneFields(text) {
    var out = {};
    var lines = text.split("\n", 60);
    for (var i = 0; i < lines.length; i++) {
      if (/^---/.test(lines[i])) break;
      var m = lines[i].match(/^(STATUS|UPDATED|LINE):[ \t]*(.*)$/);
      if (m && out[m[1]] === undefined) out[m[1]] = m[2].trim().slice(0, 600);
    }
    return out;
  }

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }

  var LANE_KIND = { done: "good", failed: "bad", running: "info" };

  // Everything from a lane file goes in through textContent.
  function draftView(lanes) {
    var wrapper = el("div");
    var h1 = el("h1", null, "RECON ");
    h1.appendChild(el("span", "badge b-warn draft-badge", "Draft"));
    wrapper.appendChild(h1);
    var finished = lanes.filter(function (l) {
      return LANES.indexOf(l.lane) >= 0 && /^(done|failed)\b/.test(l.status);
    }).length;
    draftDone = finished;
    var glance = el("section", "glance");
    glance.appendChild(el("p", null, finished + " of " + LANES.length + " recon steps done or failed. " +
      "RECON.md isn't written yet. It appears " + WHEN.RECON + ". Until then this draft shows each step's " +
      "status, when it last wrote and its one-line summary, and fills in as steps finish."));
    wrapper.appendChild(glance);

    var table = el("table", "draft");
    var head = el("thead");
    var hr = el("tr");
    ["Status", "Recon step", "Updated", "Summary"].forEach(function (h) { hr.appendChild(el("th", null, h)); });
    head.appendChild(hr);
    table.appendChild(head);
    var tbody = el("tbody");
    lanes.forEach(function (l) {
      var tr = el("tr");
      var word = (l.status.split(/\s+/)[0] || "").toLowerCase();
      var reason = l.status.slice(word.length).trim();
      var st = el("td");
      if (!l.file) st.appendChild(el("span", "badge b-off", "waiting"));
      else st.appendChild(el("span", "badge b-" + (LANE_KIND[word] || "off"), word || "no status"));
      if (word === "failed") tr.classList.add("st-bad");
      tr.appendChild(st);
      var name = el("td");
      if (l.file) {
        var a = el("a", null, l.lane);
        var path = new URL("recon/" + l.lane + ".md", DOCDIR).pathname;
        a.href = path;
        a.dataset.source = path;
        a.dataset.line = "";
        a.dataset.anchor = "";
        name.appendChild(a);
      } else {
        name.textContent = l.lane;
      }
      if (LANES.indexOf(l.lane) < 0) name.appendChild(el("span", "muted", " (not one of the nine)"));
      tr.appendChild(name);
      tr.appendChild(el("td", null, l.updated));
      var line = el("td", null, l.line);
      if (reason) {
        if (l.line) line.appendChild(document.createTextNode(" "));
        line.appendChild(el("span", "muted", "(" + reason + ")"));
      }
      if (!l.file) line.appendChild(el("span", "muted", "no file yet"));
      tr.appendChild(line);
      tbody.appendChild(tr);
    });
    table.appendChild(tbody);
    var wrap = el("div", "table-wrap");
    wrap.appendChild(table);
    wrapper.appendChild(wrap);
    return wrapper;
  }

  // ---- progress bar ----

  // Each stage of a run in plain words, for the bar's first word.
  var STAGE_WORD = {
    setup: "setting up", recon: "first look (recon)", picks: "waiting for the user's answers", plan: "planning",
    build: "building tests", wrap: "measuring and writing up", done: "finished"
  };

  var prog = document.getElementById("progress");
  var progLast = null;
  // Lanes the draft last counted as done or failed. Lane files change
  // between status writes, so the bar takes the larger count.
  var draftDone = null;

  function num(v) { return typeof v === "number" && isFinite(v) ? v : null; }
  function str(v, n) { return typeof v === "string" ? v.slice(0, n) : ""; }

  function pollProgress() {
    return fetch(new URL("progress.json", DOCDIR), { cache: "no-store" }).then(function (r) {
      if (r.status === 404) return null;
      if (!r.ok) throw new Error("HTTP " + r.status);
      return r.json();
    }).then(function (p) {
      progLast = p && typeof p === "object" ? p : null;
      paintProgress();
    }, function () { paintProgress(); });
  }

  // Each number may be missing, and the label uses what's there.
  function paintProgress() {
    var p = progLast;
    if (!p) { prog.hidden = true; fitPanel(); return; }
    var stage = str(p.stage, 20) || "run";
    var lanes = num(p.lanes_done), total = num(p.lanes_total), mut = str(p.mutation, 20), slow = str(p.slow, 20);
    var merged = num(p.merged), planned = num(p.planned), t = num(p.t), stop = num(p.stop);
    var reserve = num(p.reserve);
    var updated = num(p.updated);
    var age = updated === null ? null : Math.max(0, Date.now() / 1000 - updated);
    var parts = [], frac = null, tick = null;
    if (stage === "recon" && lanes !== null && draftDone !== null && draftDone > lanes) lanes = draftDone;
    if (stage === "recon" && lanes !== null && total) {
      parts.push(lanes + " of " + total + " recon steps done");
      frac = lanes / total;
      if (lanes >= total && mut && mut !== "done") parts.push("mutant run " + mut);
      if (lanes >= total && slow && slow !== "done") parts.push("slow-test run " + slow);
    } else if (stage === "picks" || stage === "recon") {
      if (mut && mut !== "done") parts.push("mutant run " + mut);
      if (slow && slow !== "done") parts.push("slow-test run " + slow);
    }
    if (merged !== null && planned) {
      if (stage === "plan") parts.push(planned + " tasks planned");
      else { parts.push(merged + " of " + planned + " tasks merged"); frac = merged / planned; }
    }
    // Reserve beads left to pull (testFramer-own.84).
    if (reserve !== null && reserve > 0 && stage !== "done") parts.push(reserve + " spare tasks in reserve");
    if (stage === "setup") parts.push("waiting for start");
    if ((stage === "picks" || stage === "plan") && t === null) parts.push("waiting for the build to start");
    if (stage === "done" && frac === null) frac = 1;
    if (t !== null && stop && stage !== "done") {
      // The file holds the build minute when it was written. Count on from
      // there, at most two hours, so a skewed clock or a dead run stays readable.
      var now = t + (age === null ? 0 : Math.min(Math.floor(age / 60), 120));
      parts.push("minute " + now + " of " + stop);
      tick = Math.min(now / stop, 1);
    }
    var stale = age !== null && age > STALE_S && stage !== "done" && stage !== "setup";
    if (stale) parts.push("no update for " + Math.floor(age / 60) + " min");

    prog.querySelector(".p-stage").textContent = STAGE_WORD[stage] || stage;
    prog.querySelector(".p-label").textContent = parts.join(", ");
    var status = str(p.status, 300);
    prog.querySelector(".p-status").textContent = status;
    prog.title = status;
    var track = prog.querySelector(".p-track");
    var pct = frac === null ? 0 : Math.round(Math.min(Math.max(frac, 0), 1) * 100);
    prog.querySelector(".p-fill").style.width = pct + "%";
    if (frac === null) track.removeAttribute("aria-valuenow"); else track.setAttribute("aria-valuenow", String(pct));
    track.setAttribute("aria-label", stage + " " + parts.join(", "));
    var tk = prog.querySelector(".p-tick");
    tk.hidden = tick === null;
    if (tick !== null) tk.style.left = (tick * 100) + "%";
    prog.className = "progress st-" + stage.replace(/[^a-z]/g, "") + (stale ? " stale" : "");
    prog.hidden = false;
    fitPanel();
  }

  // The source panel sits under the header, which grows with the bar.
  function fitPanel() {
    var head = document.querySelector("header.bar");
    var panelEl = document.getElementById("source");
    if (head && panelEl) panelEl.style.top = head.offsetHeight + "px";
  }
  window.addEventListener("resize", fitPanel);

  function setStamp(msg, cls) {
    stamp.textContent = msg;
    stamp.className = "stamp" + (cls ? " " + cls : "");
  }

  function now() { return new Date().toLocaleTimeString(); }

  function show(name, anchor, force) {
    return fetchDoc(name).then(function (doc) {
      if (!force && state.current === name && state.text[name] === doc.key) return;
      var changed = state.current === name && state.text[name] !== undefined;
      state.text[name] = doc.key;
      var view = doc.draft ? Promise.resolve(draftView(doc.draft)) : render(name, doc.text);
      return view.then(function (wrapper) {
        var y = window.scrollY;
        hideTip();
        main.replaceChildren.apply(main, Array.prototype.slice.call(wrapper.childNodes));
        state.current = name;
        document.title = name + (doc.draft ? " draft" : "") + ", framer docs";
        if (changed) {
          window.scrollTo(0, y);
          setStamp("updated " + now(), "flash");
        } else {
          setStamp(SNAPSHOT ? "" : "loaded " + now());
          if (anchor) jump(anchor); else window.scrollTo(0, 0);
        }
      });
    }).catch(function (e) { setStamp(String(e.message || e), "err"); });
  }

  function jump(id) {
    var el = document.getElementById(id);
    if (!el) return;
    if (el.tagName === "DETAILS") el.open = true;
    var top = el.getBoundingClientRect().top + window.scrollY - document.querySelector("header.bar").offsetHeight - 8;
    window.scrollTo(0, top);
  }

  function selectTab(name) {
    document.querySelectorAll(".tabs a").forEach(function (a) {
      a.setAttribute("aria-selected", (a.dataset.doc || a.dataset.view) === name ? "true" : "false");
    });
  }

  function exploring() { return /^#explore(\/|$)/.test(location.hash); }
  var wasExploring = false;

  function route(force) {
    var tools = document.querySelectorAll("#expand, #collapse");
    if (exploring()) {
      // explore.js draws the view. This side only steps aside.
      selectTab("explore");
      main.hidden = true;
      panel.hidden = true;
      tools.forEach(function (b) { b.hidden = true; });
      wasExploring = true;
      return Promise.resolve();
    }
    main.hidden = false;
    tools.forEach(function (b) { b.hidden = false; });
    if (wasExploring) { force = true; wasExploring = false; }
    var h;
    try { h = decodeURIComponent(location.hash.slice(1)); } catch (e) { h = location.hash.slice(1); }
    // #src/<path from the docs' directory>[/L<a>[-<b>]] opens that file in the
    // source panel with the line marked, over the doc shown. The report page
    // has no script, so its file citations land here, not on a raw file.
    var src = /^src\/(.+?)(?:\/L(\d+(?:-L?\d+)?))?$/.exec(h);
    if (src) {
      var url = new URL(src[1], DOCDIR);
      var under = state.current || "RECON";
      selectTab(under);
      return (state.current ? Promise.resolve() : show(under, null, true)).then(function () {
        if (url.origin === location.origin) openSource(url.pathname, src[2] || "", "");
      });
    }
    var parts = h.split("/");
    var name = DOCS.indexOf(parts[0]) >= 0 ? parts[0] : "RECON";
    selectTab(name);
    if (state.current === name && !force) {
      if (parts[1]) jump(parts[1]);
      return Promise.resolve();
    }
    return show(name, parts[1], true);
  }

  // ---- source panel ----
  // Any other file the docs link to. Markdown renders formatted (a toggle
  // shows its source). Other files show highlighted, wrapped and numbered.

  var panel = document.getElementById("source");
  var body = document.getElementById("source-body");
  var modeBtn = document.getElementById("source-mode");
  var shown = null; // {path, line, text, mode}

  function langFor(path, text) {
    var base = path.split("/").pop();
    var ext = base.indexOf(".") > 0 ? base.split(".").pop().toLowerCase() : "";
    if (LANG[ext]) return LANG[ext];
    var first = text.slice(0, 200).split("\n")[0];
    if (/^#!.*\b(ba|z|da)?sh\b/.test(first)) return "bash";
    if (/^#!.*python/.test(first)) return "python";
    return "plaintext";
  }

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

  function lineRange(spec) {
    var m = String(spec || "").match(/^(\d+)(?:-L?(\d+))?$/);
    if (!m) return null;
    var a = +m[1], b = m[2] ? +m[2] : a;
    return [Math.min(a, b), Math.max(a, b)];
  }

  function scrollPanelTo(el) {
    body.scrollTop = Math.max(0, el.offsetTop - body.clientHeight / 4);
  }

  function showCode(path, text, spec) {
    var lang = langFor(path, text);
    var src = text.replace(/\n$/, "");
    var lines;
    var asHtml = lang !== "plaintext" && hljs.getLanguage(lang);
    if (asHtml) {
      lines = splitHighlighted(hljs.highlight(src, { language: lang, ignoreIllegals: true }).value);
    } else {
      lines = src.split("\n");
    }
    var range = lineRange(spec);
    var box = document.createElement("div");
    box.className = "code hljs";
    var first = null;
    lines.forEach(function (l, i) {
      var n = i + 1;
      var row = document.createElement("div");
      row.className = "ln";
      row.id = "L" + n;
      var num = document.createElement("span");
      num.className = "n";
      num.textContent = n;
      var code = document.createElement("span");
      code.className = "lc";
      // asHtml: highlight.js escaped every character of the source.
      if (asHtml) code.innerHTML = l; else code.textContent = l;
      row.appendChild(num);
      row.appendChild(code);
      if (range && n >= range[0] && n <= range[1]) {
        row.classList.add("hit");
        if (!first) first = row;
      }
      box.appendChild(row);
    });
    body.replaceChildren(box);
    if (first) scrollPanelTo(first); else body.scrollTop = 0;
  }

  function showMarkdown(path, text, spec, anchor) {
    var box = document.createElement("div");
    box.className = "md";
    // html:false, as for the docs.
    box.innerHTML = md.render(text);
    box.querySelectorAll("h1, h2, h3, h4").forEach(function (h) { h.id = "src-" + slug(h.textContent); });
    badgeTables(box);
    wireLinks(box, new URL(path, location.href));
    body.replaceChildren(box);
    diagrams(box);
    var range = lineRange(spec);
    var target = null;
    if (range) {
      // The deepest block whose source lines hold the target line.
      box.querySelectorAll("[data-src-line]").forEach(function (el) {
        var a = +el.dataset.srcLine, b = +el.dataset.srcEnd;
        if (a <= range[0] && range[0] <= b) target = el;
      });
      if (target && target.tagName === "CODE") target = target.parentNode;
      if (target) target.classList.add("hit");
    } else if (anchor) {
      target = document.getElementById("src-" + anchor) || null;
    }
    if (target) scrollPanelTo(target); else body.scrollTop = 0;
  }

  function paint() {
    var isMd = /\.md$/i.test(shown.path);
    modeBtn.hidden = !isMd;
    modeBtn.textContent = shown.mode === "source" ? "Formatted" : "Source";
    if (isMd && shown.mode !== "source") showMarkdown(shown.path, shown.text, shown.line, shown.anchor);
    else showCode(shown.path, shown.text, shown.line);
  }

  function openSource(path, line, anchor) {
    hideTip();
    document.getElementById("source-name").textContent = path + (line ? ":" + line.replace("L", "") : "");
    document.getElementById("source-raw").href = path;
    body.replaceChildren();
    modeBtn.hidden = true;
    panel.hidden = false;
    fetch(path, { cache: "no-store" }).then(function (r) {
      if (!r.ok) throw new Error("HTTP " + r.status + ". The server may not reach this path.");
      var type = r.headers.get("content-type") || "";
      if (type.indexOf("text/html") === 0 && /\/$/.test(path)) throw new Error("a directory listing");
      return r.text();
    }).then(function (text) {
      shown = { path: path, line: line, anchor: anchor, text: text, mode: "formatted" };
      paint();
    }).catch(function (e) {
      body.textContent = "Couldn't load " + path + ": " + (e.message || e);
    });
  }

  // entries.js opens an entry reference here (char-3 in expectations.md).
  window.framerOpenSource = openSource;

  modeBtn.addEventListener("click", function () {
    if (!shown) return;
    shown.mode = shown.mode === "source" ? "formatted" : "source";
    paint();
  });
  document.getElementById("source-close").addEventListener("click", function () { panel.hidden = true; });
  document.addEventListener("keydown", function (e) { if (e.key === "Escape") { panel.hidden = true; hideTip(); } });

  function follow(a, e, inPanel) {
    if (a.dataset.source) {
      e.preventDefault();
      openSource(a.dataset.source, a.dataset.line, a.dataset.anchor);
      return true;
    }
    if (a.dataset.anchor !== undefined && !a.dataset.doc) {
      e.preventDefault();
      if (inPanel) {
        var t = document.getElementById("src-" + a.dataset.anchor);
        if (t) scrollPanelTo(t);
      } else {
        jump(a.dataset.anchor);
      }
      return true;
    }
    return false;
  }

  main.addEventListener("click", function (e) {
    var a = e.target.closest("a");
    if (a) {
      if (e.ctrlKey || e.metaKey || e.shiftKey || e.button !== 0) return;
      follow(a, e, false);
      return;
    }
    var tr = e.target.closest("tr.has-note");
    if (tr && !String(window.getSelection())) toggleRow(tr);
  });
  main.addEventListener("keydown", function (e) {
    if ((e.key === "Enter" || e.key === " ") && e.target.matches && e.target.matches("tr.has-note")) {
      e.preventDefault();
      toggleRow(e.target);
    }
  });
  body.addEventListener("click", function (e) {
    var a = e.target.closest("a");
    if (!a || e.ctrlKey || e.metaKey || e.shiftKey || e.button !== 0) return;
    if (a.dataset.doc) panel.hidden = true;
    follow(a, e, true);
  });

  document.getElementById("expand").addEventListener("click", function () {
    main.querySelectorAll("details.section").forEach(function (d) { d.open = true; });
  });
  document.getElementById("collapse").addEventListener("click", function () {
    main.querySelectorAll("details.section").forEach(function (d) { d.open = false; });
  });

  window.addEventListener("hashchange", function () { route(false); });

  // The snapshot line, from the attributes the export set, as text.
  function paintSnapshot() {
    var line = document.getElementById("snapshot");
    if (!line) return;
    var d = document.documentElement.dataset;
    line.textContent = "Snapshot of a finished run, read-only. Run on " + (d.snapshot || "an unknown date") +
      ", SUT commit " + (d.sutCommit || "unknown") + (d.sut ? " of " + d.sut : "") + ".";
    line.hidden = false;
    fitPanel();
  }

  if (SNAPSHOT) {
    paintSnapshot();
    route(true);
    return;
  }

  var busy = false;
  setInterval(function () {
    if (document.hidden) return;
    pollProgress();
    if (busy || !state.current || exploring()) return;
    busy = true;
    show(state.current, null, false).finally(function () { busy = false; });
  }, POLL_MS);

  pollProgress();
  route(true);
})();
