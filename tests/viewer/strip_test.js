// The block strip in banner.js (testFramer-6w8.5), run in node against a
// small stand-in DOM and fetch. usage: node strip_test.js <banner.js>
// It prints "strip ok" last when every check passes, and exits 1 on the
// first that fails.
"use strict";

var file = require("path").resolve(process.argv[2]);

function fail(msg) { console.log("FAIL: " + msg); process.exit(1); }
function eq(got, want, msg) {
  if (JSON.stringify(got) !== JSON.stringify(want)) fail(msg + ": got " + JSON.stringify(got) + ", want " + JSON.stringify(want));
}

function Node(tag) {
  this.tagName = tag.toUpperCase();
  this.children = [];
  this.dataset = {};
  this.attrs = {};
  this.listeners = {};
  this.hidden = false;
  this.className = "";
  this.value = "";
  this.own = "";
}
Object.defineProperty(Node.prototype, "textContent", {
  get: function () { return this.own + this.children.map(function (c) { return c.textContent; }).join(""); },
  set: function (v) { this.own = String(v); this.children = []; }
});
Object.defineProperty(Node.prototype, "innerHTML", {
  set: function () { fail("innerHTML was set"); }
});
Node.prototype.appendChild = function (c) { this.children.push(c); c.parentNode = this; return c; };
Node.prototype.replaceChildren = function () { this.children = Array.prototype.slice.call(arguments); };
Node.prototype.addEventListener = function (t, f) { (this.listeners[t] = this.listeners[t] || []).push(f); };
Node.prototype.setAttribute = function (k, v) { this.attrs[k] = String(v); };
Node.prototype.hasAttribute = function (k) { return k in this.attrs; };
Node.prototype.focus = function () { doc.activeElement = this; };
Node.prototype.fire = function (t, ev) {
  ev = ev || {};
  ev.stopPropagation = function () {};
  (this.listeners[t] || []).forEach(function (f) { f(ev); });
};
Node.prototype.all = function (pred, out) {
  out = out || [];
  this.children.forEach(function (c) { if (pred(c)) out.push(c); c.all(pred, out); });
  return out;
};

function page(opts) {
  var strip = new Node("section");
  strip.hidden = true;
  var root = new Node("html");
  if (opts.snapshot) root.setAttribute("data-snapshot", "x");
  var d = {
    hidden: false,
    activeElement: null,
    documentElement: root,
    getElementById: function (id) { return id === "block-strip" ? strip : null; },
    createElement: function (t) { return new Node(t); }
  };
  return { doc: d, strip: strip };
}

var doc;
var posts = [], fetched = [];
var files = {};

function run(opts) {
  var p = page(opts);
  doc = p.doc;
  global.document = doc;
  global.window = global;
  global.location = { href: "http://localhost:8888/.framer/viewer/index.html", hash: opts.hash || "#BUILD" };
  global.setInterval = function () {};
  global.fetch = function (url, init) {
    var u = String(url);
    fetched.push(u);
    if (init && init.method === "POST") {
      posts.push({ url: u, headers: init.headers, body: JSON.parse(init.body) });
      return Promise.resolve({ ok: true, status: 200, json: function () { return Promise.resolve({ id: "c" + posts.length }); } });
    }
    var name = u.replace("http://localhost:8888/.framer/", "");
    var text = files[name];
    return Promise.resolve({ ok: text !== undefined, status: text === undefined ? 404 : 200, text: function () { return Promise.resolve(text); } });
  };
  delete require.cache[require.resolve(file)];
  require(file);
  return p.strip;
}

function settle() { return new Promise(function (r) { setTimeout(r, 20); }); }

function buttons(n) { return n.all(function (c) { return c.tagName === "BUTTON"; }); }
function find(n, label) {
  var b = buttons(n).filter(function (c) { return c.textContent === label; });
  if (!b.length) fail("no button " + label + " in " + JSON.stringify(buttons(n).map(function (c) { return c.textContent; })));
  return b[0];
}

(async function () {
  var now = Math.floor(Date.now() / 1000);
  files["logs/viewer.token"] = "tok123\n";
  files["blocks.tsv"] = [
    ["b1", now, "measures-checked", "measures", "open", "retry,skip", "The run can't plan or wrap: checked decisions measured no probe"],
    ["b2", now, "disk", "disk-full", "cleared", "skip", "disk 95% full"],
    ["b3", now, "session", "session", "open", "restart,skip", "The run's session stopped. <img src=x onerror=alert(1)>"],
    ["b4", now, "bead:framer-q", "needs-frank", "open", "answer,drop", "framer-q: which total is right?"],
    ["b5", now, "x", "x", "open", "skip"]
  ].map(function (r) { return r.join("\t"); }).join("\n") + "\n";

  // A static export draws nothing and fetches nothing.
  var s = run({ snapshot: true });
  await settle();
  eq(s.hidden, true, "export strip hidden");
  eq(fetched.length, 0, "export fetches");

  // On Explore too: three open blocks, the cleared one and the short row left out.
  s = run({ hash: "#explore" });
  await settle();
  eq(s.hidden, false, "strip shown on Explore");
  var rows = s.all(function (c) { return c.className === "block-row"; });
  eq(rows.map(function (r) { return r.dataset.block; }), ["b1", "b3", "b4"], "open rows");
  eq(s.children[0].textContent, "3 things are stuck and need you.", "heading");
  if (rows[1].textContent.indexOf("<img src=x onerror=alert(1)>") < 0) fail("block text not shown as text");
  eq(buttons(rows[0]).map(function (b) { return b.textContent; }), ["Retry", "Skip", "Send"], "b1 buttons");
  eq(buttons(rows[1]).map(function (b) { return b.textContent; }), ["Restart the session", "Skip", "Send"], "b3 buttons");
  eq(buttons(rows[2]).map(function (b) { return b.textContent; }), ["Answer", "Drop"], "b4 buttons");

  // Retry posts "block b1 retry" with the token, to the inbox.
  find(rows[0], "Retry").fire("click");
  await settle();
  eq(posts.length, 1, "one post");
  eq(posts[0].url, "http://localhost:8888/.framer/inbox", "post url");
  eq(posts[0].headers["X-Framer-Token"], "tok123", "token");
  eq(posts[0].body, { cmd: "block b1 retry" }, "retry body");

  // The reply shows once the desk marks the command done.
  files["inbox-state.tsv"] = "c1\tseen\t12:00:01\t\nc1\tdone\t12:00:02\tRetrying b1: bash framer.sh measures --run.\n";
  rows = s.all(function (c) { return c.className === "block-row"; });
  find(rows[1], "Restart the session").fire("click");
  await settle();
  eq(posts[1].body, { cmd: "block b3 restart" }, "restart body");
  var noteText = s.children[s.children.length - 1].textContent;
  if (noteText.indexOf("restart for b3") < 0) fail("note names the last press: " + noteText);
  files["inbox-state.tsv"] += "c2\tdone\t12:00:05\tRestarted the session: started, pid 42, sent Resume the run.\n";
  // The poll is the interval's job. Run one by hand through a new press with no words, which sends nothing.
  rows = s.all(function (c) { return c.className === "block-row"; });
  var input = rows[0].all(function (c) { return c.tagName === "INPUT"; })[0];
  find(rows[0], "Send").fire("click");
  await settle();
  eq(posts.length, 2, "an empty box sends nothing");
  if (doc.activeElement !== input) fail("an empty box takes the focus");

  // Typed words go as "block b1 <words>".
  input.value = "rerun it with more time";
  input.fire("input");
  find(rows[0], "Send").fire("click");
  await settle();
  eq(posts[2].body, { cmd: "block b1 rerun it with more time" }, "typed body");

  // A needs-frank question goes to its bead as answer or drop.
  rows = s.all(function (c) { return c.className === "block-row"; });
  var q = rows[2].all(function (c) { return c.tagName === "INPUT"; })[0];
  q.value = "the second one";
  q.fire("input");
  find(rows[2], "Answer").fire("click");
  await settle();
  eq(posts[3].body, { cmd: "answer the second one", bead: "framer-q" }, "answer body");
  rows = s.all(function (c) { return c.className === "block-row"; });
  q = rows[2].all(function (c) { return c.tagName === "INPUT"; })[0];
  q.value = "out of scope";
  q.fire("input");
  find(rows[2], "Drop").fire("click");
  await settle();
  eq(posts[4].body, { cmd: "drop out of scope", bead: "framer-q" }, "drop body");

  // Characters the server refuses are cleaned, as steward.js cleans them.
  rows = s.all(function (c) { return c.className === "block-row"; });
  q = rows[2].all(function (c) { return c.tagName === "INPUT"; })[0];
  q.value = "(yes) keep \"current\"; it's fine";
  q.fire("input");
  find(rows[2], "Answer").fire("click");
  await settle();
  eq(posts[5].body, { cmd: "answer yes keep 'current' it's fine", bead: "framer-q" }, "cleaned answer");

  // With nothing open the strip hides.
  files["blocks.tsv"] = "b1\t" + now + "\tm\tmeasures\tcleared\tskip\tgone\n";
  delete files["inbox-state.tsv"];
  s = run({});
  await settle();
  eq(s.hidden, true, "strip hidden with nothing open");
  eq(window.framerBlocks.parse("b9\t1\ts\tk\topen\tretry,rm -rf,skip\ttext\n")[0].options, ["retry", "skip"], "bad options dropped");
  console.log("strip ok");
})().catch(function (e) { fail(e.stack || e); });
