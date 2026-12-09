// The Ask panel (testFramer-own.136). The user asks the run's analyst Claude a
// question from any view: an Explore view (map, group, file, branch tree,
// line, mutant, test, stake) or a RECON, BUILD or PRESENT row. The page
// sends the question and the view's address to the server's /.framer/ask
// endpoint. The server adds the view's context from the Explore tree and
// streams the answer back, one JSON event a line.
//
// An answer may end in PROPOSE lines. Each gets a button that posts the
// proposal to the server's inbox, as commands.js posts the user's commands, and
// the orchestrator files a bead for it. Explore and BUILD's change notes
// refresh on their own as that bead merges.
//
// Questions, answers and context labels are agent or SUT text, so this file
// builds DOM from text only. It never sets innerHTML. Answers render as
// paragraphs, bullets, code and bold, each made with textContent.
(function () {
  "use strict";

  var DOCDIR = new URL("../", location.href);
  var ASK_URL = new URL("ask", DOCDIR);
  var INBOX_URL = new URL("inbox", DOCDIR);
  var Q_MAX = 1000;
  var panel = document.getElementById("ask");
  var openBtn = document.getElementById("ask-open");
  var doc = document.getElementById("doc");
  var explore = document.getElementById("explore");
  if (!panel || !openBtn) return;
  // A static export (testFramer-1mq.3) has no analyst, so no Ask button.
  if (document.documentElement.hasAttribute("data-snapshot")) { openBtn.remove(); return; }

  var token = null;
  var busy = false;
  // The view a question goes out with. A row or mutant button sets it.
  var picked = null;
  var history = [];
  var filed = {};

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined && text !== null) e.textContent = text;
    return e;
  }
  function str(v, n) { return typeof v === "string" ? v.slice(0, n) : (typeof v === "number" ? String(v) : ""); }
  function tab() {
    if (/^#explore(\/|$)/.test(location.hash)) return "explore";
    var h = location.hash.slice(1).split("/")[0];
    return ["RECON", "BUILD", "PRESENT"].indexOf(h) >= 0 ? h : "RECON";
  }

  function getText(path) {
    return fetch(new URL(path, DOCDIR), { cache: "no-store" }).then(function (r) {
      return r.ok ? r.text() : null;
    }, function () { return null; });
  }
  function getToken() {
    if (token) return Promise.resolve(token);
    return getText("logs/viewer.token").then(function (t) { token = t ? t.trim() : null; return token; });
  }

  // ---- the view a question comes from ----

  function currentView() {
    if (picked) return picked;
    var t = tab();
    if (t === "explore") return { hash: location.hash.slice(0, 400), label: viewLabel(location.hash) };
    return { doc: t, label: t + " doc" };
  }
  function viewLabel(h) {
    var p = h.replace(/^#/, "").split("/").map(function (x) { try { return decodeURIComponent(x); } catch (e) { return x; } });
    if (p[1] === "file") return "file " + p.slice(2).join("/");
    if (p[1] === "test") return "test " + p.slice(2).join("/");
    if (p[1] === "stake") return "stake " + (p[2] || "");
    if (p[1] === "group") return "group " + p.slice(2).join("/");
    return "Explore " + (p[1] || "map");
  }

  // ---- the panel ----

  var head = el("div", "ask-head");
  var title = el("b", null, "Ask the analyst");
  var total = el("span", "ask-total muted", "");
  var close = el("button", null, "Close");
  close.type = "button";
  head.appendChild(title);
  head.appendChild(total);
  head.appendChild(close);
  var from = el("p", "ask-from muted");
  var form = el("div", "ask-form");
  var box = el("textarea");
  box.maxLength = Q_MAX;
  box.rows = 3;
  box.placeholder = "Why did this mutant survive? Is this test worth keeping?";
  box.setAttribute("aria-label", "your question");
  var send = el("button", "cmd rec", "Ask");
  send.type = "button";
  var clear = el("button", null, "This view");
  clear.type = "button";
  clear.title = "Ask about the view on screen, not the row or mutant you picked";
  form.appendChild(box);
  var row = el("div", "cmd-row");
  row.appendChild(send);
  row.appendChild(clear);
  row.appendChild(el("span", "muted ask-count", ""));
  form.appendChild(row);
  var log = el("div", "ask-log");
  panel.replaceChildren(head, from, form, log);

  function showFrom() {
    var v = currentView();
    from.textContent = "From: " + v.label + (v.row ? ". Row: " + v.row.slice(0, 160) : "");
    clear.hidden = !picked;
  }
  function open(view) {
    if (view) picked = view;
    panel.hidden = false;
    document.body.classList.add("asking");
    showFrom();
    loadTotal();
    box.focus();
  }
  openBtn.addEventListener("click", function () { if (panel.hidden) open(null); else shut(); });
  close.addEventListener("click", shut);
  function shut() { panel.hidden = true; document.body.classList.remove("asking"); }
  clear.addEventListener("click", function () { picked = null; showFrom(); });
  window.addEventListener("hashchange", function () { picked = null; if (!panel.hidden) showFrom(); });
  box.addEventListener("input", function () {
    panel.querySelector(".ask-count").textContent = box.value.length > Q_MAX - 100 ? box.value.length + "/" + Q_MAX : "";
  });
  box.addEventListener("keydown", function (e) { if (e.key === "Enter" && (e.ctrlKey || e.metaKey)) ask(); });
  send.addEventListener("click", ask);

  function setTotal(t) {
    if (!t || typeof t.questions !== "number") return;
    total.textContent = t.questions + " question" + (t.questions === 1 ? "" : "s") + ", $" + Number(t.cost_usd || 0).toFixed(4) + " this run";
  }
  function loadTotal() {
    getText("logs/ask.log").then(function (x) {
      var n = 0, c = 0;
      (x || "").split("\n").forEach(function (l) {
        var f = l.split("\t");
        if (!l || l.charAt(0) === "#" || f.length < 11) return;
        n++;
        c += parseFloat(f[9]) || 0;
      });
      setTotal({ questions: n, cost_usd: c });
    });
  }

  // ---- answers as text ----

  // One line's code spans and bold, as text nodes.
  function inline(parent, text) {
    text.split(/(`[^`\n]{1,400}`|\*\*[^*\n]{1,400}\*\*)/).forEach(function (part) {
      if (!part) return;
      if (part.length > 2 && part.charAt(0) === "`" && part.charAt(part.length - 1) === "`") parent.appendChild(el("code", null, part.slice(1, -1)));
      else if (part.length > 4 && part.slice(0, 2) === "**" && part.slice(-2) === "**") parent.appendChild(el("strong", null, part.slice(2, -2)));
      else parent.appendChild(document.createTextNode(part));
    });
  }
  // Paragraphs and "-" bullets. PROPOSE lines become buttons, so they're left out.
  function render(text) {
    var out = el("div", "ask-answer");
    var lines = String(text).slice(0, 20000).split("\n").filter(function (l) { return !/^\s*(?:[-*]\s*)?PROPOSE:/.test(l); });
    var para = [], list = null;
    function flush() {
      if (para.length) { var p = el("p"); inline(p, para.join(" ")); out.appendChild(p); para = []; }
    }
    lines.forEach(function (l) {
      var b = l.match(/^\s*[-*]\s+(.*)$/);
      if (b) {
        flush();
        if (!list) { list = el("ul"); out.appendChild(list); }
        var li = el("li");
        inline(li, b[1]);
        list.appendChild(li);
      } else if (!l.trim()) {
        flush();
        list = null;
      } else if (/^\s{4}/.test(l) || /^```/.test(l)) {
        flush();
        list = null;
        if (!/^```/.test(l)) out.appendChild(el("pre", null, l.replace(/^\s{4}/, "")));
      } else {
        list = null;
        para.push(l.replace(/^#+\s*/, ""));
      }
    });
    flush();
    return out;
  }

  // ---- proposals ----

  function propose(p, btn, note) {
    btn.disabled = true;
    getToken().then(function (t) {
      if (!t) throw new Error("no viewer token");
      return fetch(INBOX_URL, {
        method: "POST", cache: "no-store",
        headers: { "Content-Type": "application/json", "X-Framer-Token": t },
        body: JSON.stringify({ cmd: p.cmd })
      });
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (r.status === 403) token = null;
        if (!r.ok) throw new Error(str(j.error, 200) || "HTTP " + r.status);
        filed[j.id] = note;
        note.textContent = "sent as " + str(j.id, 20) + ". The orchestrator files the bead.";
        watchFiled();
      });
    }).catch(function (e) {
      btn.disabled = false;
      note.textContent = "not sent: " + (e.message || e);
    });
  }
  // Each filed proposal shows the orchestrator's reply once it's done.
  var watching = null;
  function watchFiled() {
    if (watching) return;
    watching = setInterval(function () {
      getText("inbox-state.tsv").then(function (x) {
        var left = 0;
        Object.keys(filed).forEach(function (id) {
          var st = null;
          (x || "").split("\n").forEach(function (l) {
            var f = l.split("\t");
            if (f[0] === id) st = f;
          });
          if (st && st[1] === "done") { filed[id].textContent = id + " done: " + str(st[3] || "", 300); delete filed[id]; }
          else { left++; if (st) filed[id].textContent = id + " " + str(st[1], 10) + " by the orchestrator."; }
        });
        if (!left) { clearInterval(watching); watching = null; }
      });
    }, 3000);
  }

  function proposalRow(p) {
    var r = el("div", "ask-proposal");
    var b = el("button", "cmd", "File: " + str(p.label, 200));
    b.type = "button";
    b.dataset.cmd = str(p.cmd, 600);
    var note = el("span", "muted", str(p.cmd, 600));
    b.addEventListener("click", function () { propose(p, b, note); });
    r.appendChild(b);
    r.appendChild(note);
    return r;
  }

  // ---- asking ----

  function ask() {
    var q = box.value.trim();
    if (!q || busy) { box.focus(); return; }
    var v = currentView();
    var body = { q: q.slice(0, Q_MAX), view: {} };
    ["hash", "mutant", "doc", "row"].forEach(function (k) { if (v[k]) body.view[k] = v[k]; });
    var item = el("section", "ask-item");
    item.appendChild(el("p", "ask-q", q));
    var meta = el("p", "ask-meta muted", "From " + v.label + ". Sending.");
    var tools = el("p", "ask-tools muted", "");
    var live = el("div", "ask-live");
    item.appendChild(meta);
    item.appendChild(tools);
    item.appendChild(live);
    log.insertBefore(item, log.firstChild);
    history.push(item);
    busy = true;
    send.disabled = true;
    box.value = "";
    var t0 = Date.now(), text = "";
    getToken().then(function (t) {
      if (!t) throw new Error("no viewer token, so the page can't ask");
      return fetch(ASK_URL, {
        method: "POST", cache: "no-store",
        headers: { "Content-Type": "application/json", "X-Framer-Token": t },
        body: JSON.stringify(body)
      });
    }).then(function (r) {
      if (!r.ok) {
        if (r.status === 403) token = null;
        return r.json().catch(function () { return {}; }).then(function (j) { throw new Error(str(j.error, 300) || "HTTP " + r.status); });
      }
      var reader = r.body.getReader(), dec = new TextDecoder(), buf = "";
      function pump() {
        return reader.read().then(function (res) {
          if (res.value) buf += dec.decode(res.value, { stream: true });
          var lines = buf.split("\n");
          buf = res.done ? "" : lines.pop();
          lines.forEach(function (l) {
            if (!l.trim()) return;
            var ev;
            try { ev = JSON.parse(l); } catch (e) { return; }
            onEvent(ev);
          });
          if (!res.done) return pump();
        });
      }
      return pump();
    }).catch(function (e) {
      meta.textContent = "Not answered: " + (e.message || e);
      meta.className = "ask-meta warn";
    }).then(function () {
      busy = false;
      send.disabled = false;
    });

    function onEvent(ev) {
      if (ev.type === "context") {
        meta.textContent = "From " + str(ev.view, 200) + ". Included: " + (Array.isArray(ev.included) ? ev.included.map(function (x) { return str(x, 120); }).join("; ") : "nothing") +
          " (" + str(ev.chars, 10) + " characters).";
      } else if (ev.type === "status") {
        tools.textContent = str(ev.text, 200);
      } else if (ev.type === "tool") {
        tools.textContent = str(ev.name, 40) + " " + str(ev.detail, 160);
      } else if (ev.type === "text") {
        text += str(ev.text, 20000);
        live.textContent = text;
      } else if (ev.type === "error") {
        meta.textContent = "Not answered: " + str(ev.error, 300);
        meta.className = "ask-meta warn";
        setTotal(ev.total);
      } else if (ev.type === "done") {
        live.replaceChildren(render(ev.answer || text || "(no answer)"));
        var tok = ev.tokens || {};
        tools.textContent = str(ev.id, 10) + ": " + (ev.status === "ok" ? "" : str(ev.status, 80) + ", ") + "$" + Number(ev.cost_usd || 0).toFixed(4) + ", " +
          str(ev.seconds, 10) + " s, " + str(tok.input, 10) + " in, " + str(tok.cache_read, 10) + " cached, " + str(tok.output, 10) + " out" +
          (Array.isArray(ev.denied) && ev.denied.length ? ". Refused: " + ev.denied.map(function (x) { return str(x, 40); }).join(", ") : "") +
          ". Page wait " + ((Date.now() - t0) / 1000).toFixed(1) + " s.";
        (Array.isArray(ev.proposals) ? ev.proposals.slice(0, 5) : []).forEach(function (p) {
          if (p && typeof p.cmd === "string" && /^propose /.test(p.cmd)) item.appendChild(proposalRow(p));
        });
        setTotal(ev.total);
      }
    }
  }

  // ---- Ask buttons on rows and mutants ----

  function askButton(view) {
    var b = el("button", "ask-here", "Ask");
    b.type = "button";
    b.title = "Ask the analyst about this";
    b.addEventListener("click", function (e) { e.stopPropagation(); e.preventDefault(); open(view()); });
    b.addEventListener("keydown", function (e) { e.stopPropagation(); });
    return b;
  }
  function decorate() {
    var t = tab();
    if (t !== "explore" && doc) {
      doc.querySelectorAll("tbody tr:not(.row-detail)").forEach(function (tr) {
        if (tr.querySelector(".ask-here") || !tr.cells.length) return;
        tr.cells[tr.cells.length - 1].appendChild(askButton(function () {
          var note = tr.nextElementSibling && tr.nextElementSibling.classList.contains("row-detail") ? tr.nextElementSibling.textContent : "";
          var cells = [].map.call(tr.cells, function (c) { return c.textContent.replace(/\s*Ask\s*$/, "").replace(/\s+/g, " ").trim(); });
          var rowText = (cells.join(" | ") + (note ? "\n" + note.replace(/\s+/g, " ").trim() : "")).slice(0, 2000);
          return { doc: t, row: rowText, label: t + " row " + (cells[1] || cells[0] || "").slice(0, 80) };
        }));
      });
    }
    if (t === "explore" && explore) {
      explore.querySelectorAll("[data-mutant]").forEach(function (m) {
        if (m.querySelector(".ask-here")) return;
        m.appendChild(askButton(function () {
          var id = m.dataset.mutant.slice(0, 200);
          return { hash: location.hash.slice(0, 400), mutant: id, label: viewLabel(location.hash) + ", mutant " + id };
        }));
      });
    }
  }
  [doc, explore].forEach(function (n) {
    if (n) new MutationObserver(decorate).observe(n, { childList: true, subtree: true });
  });
  decorate();
})();
