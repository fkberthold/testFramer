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

// The block strip (testFramer-6w8.5). Each open block in ../blocks.tsv
// shows here on every tab, Explore too, with its text, a button per option
// and a box for other words. A press posts "block <id> <words>" to the
// server the way commands.js posts, and the desk hands it to blocks.py.
// A block whose source is bead:<id> is the question a blocked bead puts to
// the user. Its answer goes to that bead as answer or drop, the same words
// its question panel sends. The reply shows under the strip.
//
// blocks.tsv and the replies hold agent and SUT text, so this builds DOM
// from text only. It never sets innerHTML.
(function () {
  "use strict";

  var DOCDIR = new URL("../", location.href);
  var POST_URL = new URL("inbox", DOCDIR);
  var POLL_MS = 3000;
  var BID = /^[A-Za-z0-9_-]{1,40}$/;
  var OPT = /^[a-z][a-z0-9-]{0,19}$/;
  var BEAD = /^[A-Za-z0-9][A-Za-z0-9._-]{0,119}$/;
  var LABEL = { retry: "Retry", skip: "Skip", restart: "Restart the session", answer: "Answer", drop: "Drop" };
  var strip = document.getElementById("block-strip");
  // A static export (testFramer-1mq.3) has no server to answer, so no strip.
  if (!strip || document.documentElement.hasAttribute("data-snapshot")) return;
  var token = null, blocks = [], sent = null, note = "", drafts = {}, inputs = {}, painted = null;

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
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

  // The open blocks, oldest first, each {id, t, source, kind, options, text}.
  function parse(text) {
    var out = [];
    (text || "").split("\n").forEach(function (line) {
      var c = line.split("\t");
      if (c.length !== 7 || c[4] !== "open" || !BID.test(c[0])) return;
      out.push({ id: c[0], t: +c[1] || 0, source: c[2].slice(0, 120), kind: c[3].slice(0, 40),
        options: c[5].split(",").filter(function (o) { return OPT.test(o); }).slice(0, 6), text: c[6].slice(0, 400) });
    });
    return out.slice(-12);
  }

  function send(body, label) {
    return getToken().then(function (t) {
      if (!t) throw new Error("no viewer token, so the page can't send");
      return fetch(POST_URL, {
        method: "POST", cache: "no-store",
        headers: { "Content-Type": "application/json", "X-Framer-Token": t },
        body: JSON.stringify(body)
      });
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (r.status === 403) token = null;
        if (!r.ok) throw new Error((typeof j.error === "string" ? j.error.slice(0, 200) : "") || "HTTP " + r.status);
        return j;
      });
    }).then(function (j) {
      sent = { id: typeof j.id === "string" ? j.id.slice(0, 20) : "", label: label };
      note = "Sent " + label + ". Waiting for the reply.";
      return poll();
    }, function (e) {
      sent = null;
      note = "Not sent: " + (e.message || e);
      paint();
    });
  }

  function button(label, body, what) {
    var b = el("button", "cmd", label);
    b.type = "button";
    b.addEventListener("click", function (e) { if (e) e.stopPropagation(); send(body, what); });
    return b;
  }

  // A box and its buttons. Each button sends its own words with what's typed.
  // The server takes a letter or digit, then letters, digits, spaces and
  // .,:'?!/_+=@%#- up to 300 in all, as steward.js's box sends them. A
  // double quote or backtick becomes an apostrophe and any other character
  // a space, so an answer with a parenthesis isn't refused. In smoke run
  // py-smoke-2 one was: "answer takes other arguments" (testFramer-2fw).
  function words(s) {
    var w = String(s).replace(/[\x22\x60]/g, "'").replace(/[^A-Za-z0-9 .,:'?!\/_+=@%#-]/g, " ").replace(/\s+/g, " ");
    w = w.replace(/^[^A-Za-z0-9]+/, "").trim();
    return w.slice(0, 300).trim();
  }

  function box(key, hint, buttons) {
    var span = el("span", "cmd-text");
    var input = el("input");
    input.type = "text";
    input.maxLength = 280;
    input.placeholder = hint;
    input.value = drafts[key] || "";
    input.setAttribute("aria-label", hint);
    input.addEventListener("input", function () { drafts[key] = input.value; });
    inputs[key] = input;
    span.appendChild(input);
    buttons.forEach(function (bt, i) {
      var b = el("button", "cmd", bt.label);
      b.type = "button";
      var go = function (e) {
        if (e) e.stopPropagation();
        var v = words(input.value);
        if (!v) { input.focus(); return; }
        drafts[key] = "";
        send(bt.body(v), bt.what);
      };
      b.addEventListener("click", go);
      if (i === 0) input.addEventListener("keydown", function (e) { if (e.key === "Enter") go(e); });
      span.appendChild(b);
    });
    return span;
  }

  function hhmm(t) {
    if (!t) return "";
    var d = new Date(t * 1000);
    return ("0" + d.getHours()).slice(-2) + ":" + ("0" + d.getMinutes()).slice(-2) + " ";
  }

  function row(b) {
    var div = el("div", "block-row");
    div.dataset.block = b.id;
    div.appendChild(el("p", "cmd-q", hhmm(b.t) + b.text));
    var acts = el("div", "cmd-row");
    var bead = /^bead:/.test(b.source) ? b.source.slice(5) : "";
    if (bead && BEAD.test(bead)) {
      acts.appendChild(box("q:" + b.id, "your answer, or why to drop it", [
        { label: "Answer", what: "an answer for " + bead, body: function (v) { return { cmd: "answer " + v, bead: bead }; } },
        { label: "Drop", what: "drop for " + bead, body: function (v) { return { cmd: "drop " + v, bead: bead }; } }
      ]));
    } else {
      b.options.forEach(function (o) {
        acts.appendChild(button(LABEL[o] || o, { cmd: "block " + b.id + " " + o }, o + " for " + b.id));
      });
      acts.appendChild(box("b:" + b.id, "or tell the run what to do", [
        { label: "Send", what: "your words for " + b.id, body: function (v) { return { cmd: "block " + b.id + " " + v }; } }
      ]));
    }
    div.appendChild(acts);
    return div;
  }

  // Redraw only when something shown changed, so a click never lands on a
  // button that's being replaced.
  function paint() {
    var key = JSON.stringify([blocks, note]);
    if (key === painted) return;
    // A box the user is typing in keeps its focus across the redraw.
    var focused = null;
    Object.keys(inputs).forEach(function (k) { if (document.activeElement === inputs[k]) focused = k; });
    inputs = {};
    var kids = [];
    if (blocks.length) {
      kids.push(el("p", "warn", blocks.length === 1 ? "1 thing is stuck and needs you." : blocks.length + " things are stuck and need you."));
      blocks.forEach(function (b) { kids.push(row(b)); });
    }
    if (note && (blocks.length || sent)) kids.push(el("p", "muted cmd-sent", note));
    strip.replaceChildren.apply(strip, kids);
    strip.hidden = kids.length === 0;
    painted = key;
    if (focused && inputs[focused]) {
      var again = inputs[focused];
      again.focus();
      if (again.setSelectionRange) again.setSelectionRange(again.value.length, again.value.length);
    }
  }

  function poll() {
    var jobs = [getText("blocks.tsv").then(function (x) { blocks = parse(x); })];
    if (sent && sent.id) {
      jobs.push(getText("inbox-state.tsv").then(function (x) {
        var st = null;
        (x || "").split("\n").forEach(function (l) {
          var c = l.split("\t");
          if (c[0] === sent.id) st = c;
        });
        if (st && st[1] === "done") note = "Reply to " + sent.label + ": " + (st[3] || "done").slice(0, 300);
        else if (st && st[1] === "seen") note = "Seen " + sent.label + ". Working on it.";
      }));
    }
    return Promise.all(jobs).then(paint);
  }

  window.framerBlocks = { parse: parse };
  setInterval(function () { if (!document.hidden) poll(); }, POLL_MS);
  poll();
})();
