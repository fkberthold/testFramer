// The user's commands from the page (testFramer-own.128). Each control posts
// one command from the contract's "the user says" table to the viewer's own
// server, which appends it to ../inbox.tsv. The run's desk (desk.py,
// testFramer-6w8.1) takes it within seconds, even while the orchestrator is
// busy: it applies a mechanical word itself, hands judgment to the steward,
// or saves it for the orchestrator. ../inbox-state.tsv holds each command's
// state and reply, and the page says where it stands (testFramer-6w8.3):
// "Done: <reply>", "With the steward since HH:MM", or "Saved. The run is
// busy with <step> since T+n, and takes this when that finishes.", the step
// from progress.json.
//
// What shows where:
// - RECON: each open pick in ../picks.md, its brief whole, with a button
//   per option and a box for a longer answer.
// - RECON and BUILD at approve: the plan from ../plan.json (bead counts,
//   the cut, the reserve in rank order and the Skipped list) and each
//   "warning:" line in the run bead's notes, all above go, and edit with
//   the user's words (testFramer-own.165). Each plan question in ../picks.md
//   with its level and an answer box, also above go. BUILD keeps an open
//   one after go (testFramer-own.171).
// - BUILD: the bead framer-gate is reading with the user live (accept, rework,
//   drop, ask, diff, lines), read and drop for each other bead awaiting
//   read, an answer box and a drop box for each question a blocked bead puts to the user in
//   progress.json, read and rework on each row of the Read queue, and a
//   change note per merge from explore/tree.json. Every gate word, the
//   queue's rework too, carries the bead it shows. The server refuses one
//   without it, and the session one whose bead isn't under read
//   (testFramer-own.230).
// - PRESENT at wrap and done: Hand back (testFramer-6w8.16), which the desk
//   starts as a job, and once ../handback/SUMMARY.md exists, its result
//   line, the PR command and links to the summary, the patch and the bundle.
// - Every doc tab: a warning when a command waits 30 s to be picked up.
// - Every doc tab: a Say bar for the other words, and the last commands
//   with where each stands.
//
// picks.md, the inbox, replies and notes are agent or SUT text, so this
// file builds DOM from text only. It never sets innerHTML.
(function () {
  "use strict";

  var DOCDIR = new URL("../", location.href);
  var POST_URL = new URL("inbox", DOCDIR);
  var POLL_MS = 3000;
  var box = document.getElementById("controls");
  var doc = document.getElementById("doc");
  // A static export (testFramer-1mq.3) has no inbox, so no controls.
  if (!box || !doc || document.documentElement.hasAttribute("data-snapshot")) return;

  var token = null;
  var prog = null, picks = [], asks = [], inbox = [], states = {}, notes = null;
  // The plan framer-plan wrote, for the go panel.
  var plan = null;
  // ../handback/SUMMARY.md, for the hand-back panel on PRESENT.
  var handback = null;
  var sentNote = "";
  // When this page first saw each command still sent, by id.
  var firstSent = {};
  var STALE_MS = 30000;
  // Each panel keeps what the user typed across redraws.
  var drafts = {};

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  function str(v, n) { return typeof v === "string" ? v.slice(0, n) : ""; }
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

  // ---- sending ----

  function send(cmd, extra) {
    var body = { cmd: cmd };
    if (extra && extra.pick) body.pick = extra.pick;
    if (extra && extra.bead) body.bead = extra.bead;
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
        if (!r.ok) throw new Error(str(j.error, 200) || "HTTP " + r.status);
        return j;
      });
    }).then(function (j) {
      sentNote = "sent " + str(j.id, 20) + ": " + cmd;
      return poll();
    }, function (e) {
      sentNote = "not sent: " + (e.message || e);
      paint();
    });
  }

  function button(label, cmd, extra, cls) {
    var b = el("button", "cmd" + (cls ? " " + cls : ""), label);
    b.type = "button";
    b.dataset.cmd = cmd;
    b.addEventListener("click", function (e) { e.stopPropagation(); send(cmd, extra); });
    return b;
  }

  // A word that takes the user's text: a box, then the button sends "word text".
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

  function withText(key, word, label, hint, extra, prefix) {
    var span = el("span", "cmd-text");
    var input = el("input");
    input.type = "text";
    input.placeholder = hint;
    input.maxLength = 300;
    input.value = drafts[key] || "";
    input.dataset.key = key;
    input.addEventListener("input", function () { drafts[key] = input.value; });
    input.addEventListener("click", function (e) { e.stopPropagation(); });
    var b = el("button", "cmd", label);
    b.type = "button";
    b.dataset.cmd = word;
    function go(e) {
      if (e) e.stopPropagation();
      var v = words(input.value);
      if (!v) { input.focus(); return; }
      drafts[key] = "";
      send((prefix !== undefined ? prefix : word + " ") + v, extra);
    }
    b.addEventListener("click", go);
    input.addEventListener("keydown", function (e) { if (e.key === "Enter") go(e); });
    span.appendChild(input);
    span.appendChild(b);
    return span;
  }

  // ---- reading ----

  // Each "## key" block of picks.md whose Pick: line is empty.
  function parsePicks(text) {
    var out = [];
    if (!text) return out;
    text.split(/\n(?=## )/).forEach(function (block) {
      var m = block.match(/^## (\S+)/);
      if (!m) return;
      var lines = block.split("\n").slice(1);
      var pick = lines.filter(function (l) { return /^Pick:/.test(l); })[0];
      if (pick === undefined || !/^Pick:\s*$/.test(pick)) return;
      var field = function (k) {
        var l = lines.filter(function (x) { return x.indexOf(k + ":") === 0; })[0];
        return l ? l.slice(k.length + 1).trim() : "";
      };
      var brief = [];
      for (var i = 0; i < lines.length; i++) {
        if (/^Pick:/.test(lines[i])) break;
        brief.push(lines[i]);
      }
      out.push({
        key: m[1].slice(0, 80),
        kind: field("Kind"),
        options: field("Options").split(/,\s*/).filter(Boolean).slice(0, 12),
        rec: (field("Rec").match(/^(\S+)/) || [])[1] || "",
        brief: brief.join("\n").trim().slice(0, 6000)
      });
    });
    return out;
  }

  // The plan's questions in picks.md (testFramer-own.171): each block with
  // a Level line, or one framer-plan asked. Its Pick holds char [default]
  // until the user answers, so the build goes on with a characterization oracle.
  // A Pick: line ends in its provenance tag. Any tag but a recon or agent
  // one is the user's answer, so this holds before and after an export
  // shows the tag as [user] (testFramer-1mq.14).
  function answeredBy(pick) {
    var m = /\s*\[(\w+)\]\s*$/.exec(pick || "");
    if (!m || ["default", "claude", "agreed", "attested"].indexOf(m[1]) >= 0) return "";
    return pick.slice(0, m.index).slice(0, 300);
  }
  function parseAsks(text) {
    var out = [];
    if (!text) return out;
    text.split(/\n(?=## )/).forEach(function (block) {
      var m = block.match(/^## (\S+)/);
      if (!m) return;
      var lines = block.split("\n").slice(1);
      var field = function (k) {
        var l = lines.filter(function (x) { return x.indexOf(k + ":") === 0; })[0];
        return l === undefined ? null : l.slice(k.length + 1).trim();
      };
      var level = field("Level");
      if (level === null && !/^framer-plan\b/.test(field("Asked-by") || "")) return;
      var pick = field("Pick") || "";
      out.push({
        key: m[1].slice(0, 80),
        q: (field("Q") || "").slice(0, 600),
        need: (field("Need") || "").slice(0, 400),
        level: (level || "").slice(0, 300),
        answered: answeredBy(pick)
      });
    });
    return out.slice(0, 12);
  }

  // plan.json as the go panel shows it, or null when it isn't there.
  function parsePlan(text) {
    var doc;
    try { doc = text ? JSON.parse(text) : null; } catch (e) { return null; }
    if (!doc || !Array.isArray(doc.nodes)) return null;
    var out = { cut: "", warn: [], beads: [], reserve: [], skipped: [], caps: 0, tests: 0 };
    doc.nodes.forEach(function (n) {
      if (!n || typeof n !== "object") return;
      var labels = Array.isArray(n.labels) ? n.labels : [];
      var id = str(n.id, 80), title = str(n.title, 160), desc = str(n.description, 2000);
      if (n.type === "epic" || n.key === "run") {
        var notes = str(n.notes, 4000);
        var m = notes.match(/^cut:.*$/m);
        if (m) out.cut = m[0].slice(0, 200);
        out.warn = notes.split("\n").filter(function (l) { return /^warning:\s*\S/.test(l); })
          .slice(0, 10).map(function (l) { return l.replace(/^warning:\s*/, "").slice(0, 400); });
        return;
      }
      if (n.status === "deferred") {
        var why = desc.replace(/^Skipped\.\s*/, "").split("\n\n")[0].slice(0, 300);
        out.skipped.push(title + " (" + id + ")" + (why ? ": " + why : ""));
      } else if (labels.indexOf("reserve") >= 0) {
        var r = desc.match(/Reserve:\s*rank\s*(\d+)(?:,\s*estimate\s*(\d+)\s*min)?/);
        out.reserve.push({ rank: r ? +r[1] : 99, text: title + " (" + id + ")" + (r && r[2] ? ", estimate " + r[2] + " min" : "") });
      } else {
        if (labels.indexOf("capability") >= 0) out.caps++; else out.tests++;
        out.beads.push(id + ": " + title);
      }
    });
    out.reserve.sort(function (a, b) { return a.rank - b.rank; });
    out.reserve = out.reserve.map(function (r, i) { return (i + 1) + ". " + r.text; });
    return out;
  }

  function tsv(text, n) {
    if (!text) return [];
    return text.split("\n").filter(Boolean).map(function (l) { return l.split("\t").slice(0, n); });
  }

  function poll() {
    var t = tab();
    if (t === "explore") return Promise.resolve();
    var jobs = [
      getText("progress.json").then(function (x) { try { prog = x ? JSON.parse(x) : null; } catch (e) { prog = null; } }),
      getText("inbox.tsv").then(function (x) { inbox = tsv(x, 4); }),
      getText("inbox-state.tsv").then(function (x) {
        states = {};
        tsv(x, 4).forEach(function (r) { states[r[0]] = { state: r[1], time: r[2], reply: r[3] || "" }; });
      })
    ];
    if (t === "RECON" || t === "BUILD") jobs.push(getText("picks.md").then(function (x) { picks = parsePicks(x); asks = parseAsks(x); }));
    if (t === "RECON" || t === "BUILD") {
      jobs.push(getText("plan.json").then(function (x) { plan = parsePlan(x); }));
    }
    if (t === "PRESENT") jobs.push(getText("handback/SUMMARY.md").then(function (x) { handback = x; }));
    if (t === "BUILD") jobs.push(fetch(new URL("explore/tree.json", location.href), { cache: "no-store" }).then(function (r) {
      return r.ok ? r.json() : null;
    }).then(function (d) { notes = d && Array.isArray(d.notes) ? d : null; }, function () { notes = null; }));
    return Promise.all(jobs).then(paint);
  }

  // ---- drawing ----

  function stateOf(id) { return states[id] ? states[id].state : "sent"; }

  // The newest command aimed at this target, for the state beside a control.
  function lastFor(target) {
    for (var i = inbox.length - 1; i >= 0; i--) if (inbox[i][2] === target) return inbox[i];
    return null;
  }

  // Where a command stands. The desk writes apply, steward or queued, an
  // old watcher seen, and a reply done. Each maps to a short badge, its
  // colour class and the sentence the page shows.
  var BADGES = {
    sent: ["sent", "st-sent"], apply: ["taking", "st-seen"], queued: ["saved", "st-seen"],
    seen: ["saved", "st-seen"], steward: ["steward", "st-seen"], done: ["done", "st-done"]
  };
  function badgeOf(s) { return Object.prototype.hasOwnProperty.call(BADGES, s) ? BADGES[s] : ["saved", "st-seen"]; }

  // The run's step from progress.json, in plain words.
  var STEPS = {
    setup: "setup", recon: "recon", picks: "the picks", plan: "the plan", approve: "the plan",
    build: "a build step", wrap: "the wrap", done: "the wrap"
  };
  function two(n) { return (n < 10 ? "0" : "") + n; }
  function savedText() {
    var step = prog ? str(prog.step, 20) : "";
    var what = Object.prototype.hasOwnProperty.call(STEPS, step) ? STEPS[step] : "its current step";
    var since = "";
    if (prog && typeof prog.t === "number") since = " since T+" + prog.t;
    else if (prog && typeof prog.updated === "number") {
      var d = new Date(prog.updated * 1000);
      since = " since " + two(d.getHours()) + ":" + two(d.getMinutes());
    }
    return "Saved. The run is busy with " + what + since + ", and takes this when that finishes.";
  }

  function stateText(id) {
    var s = stateOf(id), st = states[id] || {};
    if (s === "done") return "Done: " + str(st.reply, 300);
    if (s === "steward") return "With the steward since " + str(st.time, 5);
    if (s === "apply") return "Taking it now.";
    if (s === "sent") return "Sent. Not picked up yet.";
    return savedText();
  }

  function stateBadge(row) {
    var b = badgeOf(stateOf(row[0]));
    var e = el("span", "badge cmd-state " + b[1], b[0]);
    e.title = str(row[3], 300) + ": " + stateText(row[0]);
    return e;
  }

  function pickPanel(p) {
    var sec = el("section", "cmd-panel cmd-pick");
    sec.dataset.pick = p.key;
    var h = el("h3", null, "Decide " + p.key + (p.kind ? " (" + p.kind + ")" : ""));
    var last = lastFor("pick:" + p.key);
    if (last) { h.appendChild(document.createTextNode(" ")); h.appendChild(stateBadge(last)); }
    sec.appendChild(h);
    sec.appendChild(el("pre", "cmd-brief", p.brief));
    var row = el("div", "cmd-row");
    p.options.forEach(function (o) {
      if (!/^[A-Za-z0-9][A-Za-z0-9._+-]{0,40}$/.test(o)) return;
      row.appendChild(button(o + (o === p.rec ? " (rec)" : ""), o, { pick: p.key }, o === p.rec ? "rec" : ""));
    });
    row.appendChild(withText("pick:" + p.key, "", "Answer", "or a longer answer", { pick: p.key }, ""));
    sec.appendChild(row);
    return sec;
  }

  function list(cls, items) {
    var ul = el("ul", cls);
    items.forEach(function (x) { ul.appendChild(el("li", null, x)); });
    return ul;
  }

  // Each plan question: what the planner needs from the user, the level it
  // delivers now and after his answer, and a way to answer it. An answer
  // goes as a pick, like any other (testFramer-own.171).
  function askRows(sec, open) {
    var shown = asks.filter(function (a) { return !open || !a.answered; });
    if (!shown.length) return;
    sec.appendChild(el("p", "muted", "Questions from the plan. The build doesn't wait for them:"));
    shown.forEach(function (a) {
      var div = el("div", "plan-ask");
      div.dataset.pick = a.key;
      var q = el("p", "plan-ask-q", a.q || a.key);
      var last = lastFor("pick:" + a.key);
      if (last) { q.appendChild(document.createTextNode(" ")); q.appendChild(stateBadge(last)); }
      div.appendChild(q);
      if (a.need) div.appendChild(el("p", "muted plan-ask-need", "Needs: " + a.need));
      div.appendChild(el("p", "plan-ask-level", "Level: " + (a.level || "not stated")));
      if (a.answered) {
        div.appendChild(el("p", "muted", "Answered: " + a.answered));
      } else {
        var row = el("div", "cmd-row");
        row.appendChild(button("current", "current", { pick: a.key }));
        row.appendChild(withText("pick:" + a.key, "", "Answer", "what it should do", { pick: a.key }, ""));
        div.appendChild(row);
      }
      sec.appendChild(div);
    });
  }

  // What go approves, above the button: warnings first, then the plan's
  // questions, the counts and the cut, the reserve and the Skipped list.
  function planPanel() {
    var sec = el("section", "cmd-panel cmd-plan");
    sec.appendChild(el("h3", null, "Plan ready. go, or edit what should change?"));
    if (plan) plan.warn.forEach(function (w) { sec.appendChild(el("p", "warn plan-warn", w)); });
    askRows(sec, false);
    if (plan) {
      var n = plan.beads.length + plan.reserve.length + plan.skipped.length;
      sec.appendChild(el("p", "plan-summary", n + " beads: " + plan.caps + " capability, " + plan.tests + " test, " +
        plan.reserve.length + " reserve, " + plan.skipped.length + " skipped." + (plan.cut ? " " + plan.cut : "")));
      var det = el("details", "plan-beads-wrap");
      det.appendChild(el("summary", null, "Planned beads (" + plan.beads.length + ")"));
      det.appendChild(list("plan-beads", plan.beads));
      sec.appendChild(det);
      if (plan.reserve.length) {
        sec.appendChild(el("p", "muted", "Reserve, pulled top first when planned work runs out:"));
        sec.appendChild(list("plan-reserve", plan.reserve));
      }
      sec.appendChild(el("p", "muted", plan.skipped.length ? "Skipped:" : "Skipped: nothing."));
      sec.appendChild(list("plan-skipped", plan.skipped));
    } else {
      sec.appendChild(el("p", "muted", "No plan.json yet, so the plan can't show here."));
    }
    var row = el("div", "cmd-row");
    row.appendChild(button("go", "go", null, "rec"));
    row.appendChild(withText("edit", "edit", "edit", "what should change", null));
    sec.appendChild(row);
    return sec;
  }

  function gatePanel(live, others) {
    var sec = el("section", "cmd-panel cmd-gate");
    if (live) {
      sec.dataset.bead = live;
      var h = el("h3", null, "Reading " + live + " live");
      var last = lastFor("bead:" + live);
      if (last) { h.appendChild(document.createTextNode(" ")); h.appendChild(stateBadge(last)); }
      sec.appendChild(h);
      var a = el("a", null, "brief");
      a.href = new URL("briefs/" + encodeURIComponent(live) + ".md", DOCDIR).pathname;
      a.dataset.source = a.getAttribute("href");
      a.dataset.line = "";
      a.dataset.anchor = "";
      var p = el("p", "muted", "The brief, then accept, rework or drop. ");
      p.appendChild(a);
      sec.appendChild(p);
      var row = el("div", "cmd-row");
      row.appendChild(button("accept", "accept", { bead: live }, "rec"));
      row.appendChild(button("diff", "diff", { bead: live }));
      row.appendChild(button("lines", "lines", { bead: live }));
      row.appendChild(withText("rework:" + live, "rework", "rework", "why", { bead: live }));
      row.appendChild(withText("drop:" + live, "drop", "drop", "why", { bead: live }));
      row.appendChild(withText("ask:" + live, "ask", "ask", "your question", { bead: live }));
      sec.appendChild(row);
    }
    if (others.length) {
      sec.appendChild(el("p", "muted", "Awaiting read:"));
      others.forEach(function (id) {
        var r2 = el("div", "cmd-row");
        r2.dataset.bead = id;
        r2.appendChild(button("read " + id, "read " + id));
        r2.appendChild(withText("drop:" + id, "drop", "drop " + id, "why", { bead: id }));
        sec.appendChild(r2);
      });
    }
    return sec;
  }

  // A blocked bead's question to the user (testFramer-own.141). The answer goes to
  // that bead as "answer <words>", which unblocks it, or the user drops it.
  function questionPanel(q) {
    var id = str(q.id, 80);
    var sec = el("section", "cmd-panel cmd-question");
    sec.dataset.bead = id;
    var h = el("h3", null, "Question for " + id);
    var last = lastFor("bead:" + id);
    if (last) { h.appendChild(document.createTextNode(" ")); h.appendChild(stateBadge(last)); }
    sec.appendChild(h);
    sec.appendChild(el("p", "cmd-q", str(q.q, 600)));
    var row = el("div", "cmd-row");
    row.appendChild(withText("answer:" + id, "answer", "Answer", "your answer", { bead: id }));
    row.appendChild(withText("qdrop:" + id, "drop", "drop", "why", { bead: id }));
    sec.appendChild(row);
    return sec;
  }

  // The newest command, when it has stayed sent for STALE_MS, or null.
  function staleSent() {
    var now = Date.now(), out = null;
    inbox.forEach(function (r) {
      if (stateOf(r[0]) !== "sent") { delete firstSent[r[0]]; return; }
      if (!firstSent[r[0]]) firstSent[r[0]] = now;
      if (now - firstSent[r[0]] >= STALE_MS) out = r;
    });
    return out;
  }

  // A command still sent after 30 s. It's saved, and the desk takes it
  // once it's back, so the page says that and asks nothing of the user.
  function deafPanel(stale) {
    var sec = el("section", "cmd-panel cmd-deaf");
    sec.appendChild(el("p", "warn", "Saved. " + str(stale[3], 80) + " (" + str(stale[0], 20) +
      ") has waited 30 s to be picked up, which usually takes a few seconds. It stays saved and is taken as soon as the run picks up again."));
    return sec;
  }

  function pct(a, b) { return b ? (100 * a / b).toFixed(1) + "%" : "?"; }

  function noteText(n) {
    var parts = ["T+" + n.t + " " + str(n.id, 80) + " merged " + (n.event === "auto" ? "on its checks" : "after a live read") +
      (n.sha ? " (" + str(n.sha, 12) + ")" : "") + "."];
    if (n.test) parts.push("Test added: " + str(n.test, 160) + ".");
    if (n.kills_run) {
      var k = Array.isArray(n.killed) ? n.killed : [], s = Array.isArray(n.survived) ? n.survived : [];
      parts.push("Mutants killed: " + k.length + (k.length ? " (" + k.slice(0, 5).map(function (x) { return str(x, 60); }).join(", ") + ")" : "") +
        (s.length ? ", " + s.length + " survived" : "") + ".");
    } else {
      parts.push("Mutants: no kill check ran.");
    }
    var c = n.coverage;
    if (n.module && c && typeof c.stmts === "number") {
      var line = str(n.module, 160) + ": ";
      if (typeof c.before === "number") line += c.before + " of " + c.stmts + " lines (" + pct(c.before, c.stmts) + ") before";
      else line += "no coverage before";
      // A merge runs no coverage, so after is the last measure, with every
      // merge in it, never this merge's own share.
      if (typeof c.after === "number") line += ", " + c.after + " (" + pct(c.after, c.stmts) + ") at the last measure, all merges in.";
      else line += ", after not measured yet (measured at wrap).";
      parts.push(line);
    } else if (n.module) {
      parts.push(str(n.module, 160) + ": coverage not measured.");
    }
    return parts.join(" ");
  }

  function notesPanel() {
    var sec = el("section", "cmd-panel cmd-notes");
    sec.appendChild(el("h3", null, "Change notes"));
    var list = notes.notes.slice(-8).reverse();
    if (!list.length) { sec.appendChild(el("p", "muted", "No merge yet.")); return sec; }
    var ul = el("ul");
    list.forEach(function (n) { if (n && typeof n === "object") ul.appendChild(el("li", null, noteText(n))); });
    sec.appendChild(ul);
    return sec;
  }

  // The hand-back: the button, and SUMMARY.md's verdict and PR line once
  // it's written. A link opens the file in the doc pane, as the brief does.
  function handbackPanel() {
    var sec = el("section", "cmd-panel cmd-handback");
    var h = el("h3", null, "Hand the tests back");
    var last = null;
    inbox.forEach(function (r) { if (r[2] === "-" && r[3] === "handback") last = r; });
    if (last) { h.appendChild(document.createTextNode(" ")); h.appendChild(stateBadge(last)); }
    sec.appendChild(h);
    sec.appendChild(el("p", "muted", "Puts each new test where the project keeps its own, in a fresh copy of their repo, " +
      "runs their test command there, and writes a patch, a bundle and a summary. It takes a few minutes."));
    if (handback) {
      var lines = handback.split("\n");
      var head = str(lines[0], 300).replace(/^#\s*/, "");
      sec.appendChild(el("p", /FAILED/.test(head) ? "warn" : null, head));
      var pr = lines.filter(function (l) { return l.indexOf("PR: ") === 0; })[0];
      if (pr) sec.appendChild(el("p", null, str(pr, 300).replace(/`/g, "")));
      var p = el("p", "muted", "Files: ");
      ["SUMMARY.md", "tests.patch", "tests.bundle"].forEach(function (f, i) {
        var a = el("a", null, f);
        a.href = new URL("handback/" + f, DOCDIR).pathname;
        if (f === "SUMMARY.md") { a.dataset.source = a.getAttribute("href"); a.dataset.line = ""; a.dataset.anchor = ""; }
        if (i) p.appendChild(document.createTextNode(", "));
        p.appendChild(a);
      });
      sec.appendChild(p);
    }
    var row = el("div", "cmd-row");
    row.appendChild(button("Hand back", "handback", null, handback ? "" : "rec"));
    sec.appendChild(row);
    return sec;
  }

  // stop at takes T+minutes, and a bare number gets its T+ here.
  var SAY = [
    ["hold", ""], ["hold survivors", ""], ["resume", ""], ["pull", "bead id"], ["read", "bead id"], ["cap", "n"], ["extend", "minutes"],
    ["stop at", "T+minutes"], ["stop now", ""], ["clock started", "HH:MM"], ["dictate", ""], ["done", ""], ["ok", ""], ["rec", ""]
  ];

  function sayBar() {
    var sec = el("section", "cmd-panel cmd-say");
    var row = el("div", "cmd-row");
    row.appendChild(el("span", "muted", "Say: "));
    var sel = el("select");
    sel.setAttribute("aria-label", "command");
    SAY.forEach(function (s) { var o = el("option", null, s[0]); o.value = s[0]; sel.appendChild(o); });
    sel.value = drafts["say-word"] || "hold";
    var input = el("input");
    input.type = "text";
    input.maxLength = 100;
    input.setAttribute("aria-label", "argument");
    input.value = drafts["say-arg"] || "";
    function hint() {
      var h = SAY.filter(function (s) { return s[0] === sel.value; })[0][1];
      input.placeholder = h;
      input.hidden = !h;
    }
    hint();
    sel.addEventListener("change", function () { drafts["say-word"] = sel.value; hint(); });
    input.addEventListener("input", function () { drafts["say-arg"] = input.value; });
    var b = el("button", "cmd", "Send");
    b.type = "button";
    function go() {
      var arg = input.hidden ? "" : words(input.value);
      if (!input.hidden && !arg) { input.focus(); return; }
      if (sel.value === "stop at" && /^[0-9]+$/.test(arg)) arg = "T+" + arg;
      drafts["say-arg"] = "";
      send(sel.value + (arg ? " " + arg : ""));
    }
    b.addEventListener("click", go);
    input.addEventListener("keydown", function (e) { if (e.key === "Enter") go(); });
    row.appendChild(sel);
    row.appendChild(input);
    row.appendChild(b);
    if (sentNote) row.appendChild(el("span", "cmd-sent muted", sentNote));
    sec.appendChild(row);
    return sec;
  }

  function logPanel() {
    var sec = el("section", "cmd-panel cmd-log");
    if (!inbox.length) return sec;
    sec.appendChild(el("h3", null, "Sent from this page"));
    var table = el("table", "cmd-table");
    var head = el("tr");
    ["State", "Command", "For", "Sent", "Reply"].forEach(function (h) { head.appendChild(el("th", null, h)); });
    var th = el("thead");
    th.appendChild(head);
    table.appendChild(th);
    var tb = el("tbody");
    inbox.slice(-6).reverse().forEach(function (r) {
      var tr = el("tr");
      tr.dataset.id = str(r[0], 20);
      var s = el("td");
      s.appendChild(stateBadge(r));
      tr.appendChild(s);
      tr.appendChild(el("td", "cmd-cell", str(r[3], 300)));
      tr.appendChild(el("td", null, str(r[2], 90) === "-" ? "" : str(r[2], 90)));
      tr.appendChild(el("td", null, str(r[1], 20).slice(11)));
      tr.appendChild(el("td", "cmd-reply", stateText(r[0])));
      tb.appendChild(tr);
    });
    table.appendChild(tb);
    var wrap = el("div", "table-wrap");
    wrap.appendChild(table);
    sec.appendChild(wrap);
    return sec;
  }

  var painted = null;

  function paint() {
    var t = tab();
    box.hidden = t === "explore";
    if (box.hidden) return;
    // Redraw only when something shown changed, so a click never lands on
    // a button that's being replaced.
    var stale = staleSent();
    var deaf = !!stale;
    var key = JSON.stringify([t, prog && [prog.step, prog.awaiting, prog.live, prog.questions, prog.t, prog.updated], picks, asks, inbox, states,
      notes && notes.notes, sentNote, deaf, stale && stale[0], plan, handback]);
    if (key === painted) { decorate(); return; }
    // A box the user is typing in keeps its focus across the redraw.
    var focused = document.activeElement && box.contains(document.activeElement) ? document.activeElement.dataset.key : null;
    if (document.activeElement && box.contains(document.activeElement) && document.activeElement.tagName === "SELECT") return;
    var kids = [];
    var step = prog ? str(prog.step, 20) : "";
    if (deaf) kids.push(deafPanel(stale));
    if (t === "RECON") picks.forEach(function (p) { kids.push(pickPanel(p)); });
    if (step === "approve" && (t === "RECON" || t === "BUILD")) kids.push(planPanel());
    // After go, a plan question still open stays answerable on BUILD.
    if (step !== "approve" && t === "BUILD") {
      var qsec = el("section", "cmd-panel cmd-asks");
      qsec.appendChild(el("h3", null, "Plan questions"));
      askRows(qsec, true);
      if (qsec.childNodes.length > 1) kids.push(qsec);
    }
    if (t === "BUILD" && prog) {
      var aw = Array.isArray(prog.awaiting) ? prog.awaiting.filter(function (x) { return typeof x === "string"; }) : [];
      var live = typeof prog.live === "string" && aw.indexOf(prog.live) >= 0 ? prog.live.slice(0, 80) : null;
      var others = aw.filter(function (x) { return x !== live; }).map(function (x) { return x.slice(0, 80); });
      if (live || others.length) kids.push(gatePanel(live, others));
      var qs = Array.isArray(prog.questions) ? prog.questions : [];
      qs.forEach(function (q) { if (q && typeof q.id === "string") kids.push(questionPanel(q)); });
    }
    if (t === "BUILD" && notes) kids.push(notesPanel());
    if (t === "PRESENT" && (step === "wrap" || step === "done")) kids.push(handbackPanel());
    kids.push(sayBar());
    kids.push(logPanel());
    box.replaceChildren.apply(box, kids);
    painted = key;
    if (focused) {
      var again = box.querySelector('input[data-key="' + focused.replace(/["\\]/g, "") + '"]');
      if (again) { again.focus(); again.setSelectionRange(again.value.length, again.value.length); }
    }
    decorate();
  }

  // ---- the Read queue rows in BUILD.md ----

  // Each row of the Read queue section gets read and rework. The doc
  // redraws when BUILD.md changes, so this runs after each redraw too.
  function decorate() {
    if (tab() !== "BUILD") return;
    var sec = doc.querySelector("details#read-queue");
    if (!sec) return;
    sec.querySelectorAll("tbody tr:not(.row-detail)").forEach(function (tr) {
      if (tr.querySelector(".cmd-inline")) return;
      var m = (tr.cells[1] ? tr.cells[1].textContent : "").match(/\(([A-Za-z0-9][A-Za-z0-9._-]{0,79})\)\s*$/);
      if (!m) return;
      var id = m[1];
      var full = /^framer-/.test(id) ? id : "framer-" + id;
      var span = el("span", "cmd-inline");
      span.addEventListener("click", function (e) { e.stopPropagation(); });
      span.addEventListener("keydown", function (e) { e.stopPropagation(); });
      span.appendChild(button("read", "read " + full));
      span.appendChild(withText("qrework:" + full, "rework", "rework", "why", { bead: full }, "rework " + full + " "));
      tr.cells[tr.cells.length - 1].appendChild(span);
    });
  }

  new MutationObserver(function () { decorate(); }).observe(doc, { childList: true });
  window.addEventListener("hashchange", function () { paint(); poll(); });
  setInterval(function () { if (!document.hidden) poll(); }, POLL_MS);
  poll();
})();
