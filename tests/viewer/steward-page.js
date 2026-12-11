// Runs templates/framer/viewer/steward.js in a stand-in page, for tests/viewer.bats.
//
// usage: node steward-page.js <steward.js> [snapshot]
//
// The page has a #controls section, a viewer token and a server that takes
// a post as c7. The test types a line with quotes and a semicolon and
// presses Enter, then polls twice: c7 is with the steward, then done with
// a reply that holds HTML. Then it sends a line of only punctuation. It
// prints one JSON object: the box's label, where it sits, each post, the
// status line after each step and how many fetches ran. Any innerHTML
// write throws.
"use strict";
const fs = require("fs");
const vm = require("vm");

const src = fs.readFileSync(process.argv[2], "utf8");
const snapshot = process.argv[3] === "snapshot";

class El {
  constructor(tag) {
    this.tagName = tag.toUpperCase();
    this.children = [];
    this.parentNode = null;
    this.attrs = {};
    this.style = {};
    this.listeners = {};
    this.text = "";
    this.className = "";
    this.hidden = false;
    this.value = "";
    this.dataset = {};
    this.disabled = false;
    this.id = "";
  }
  appendChild(c) { if (c.parentNode) c.parentNode.removeChild(c); c.parentNode = this; this.children.push(c); return c; }
  insertBefore(c, ref) {
    if (c.parentNode) c.parentNode.removeChild(c);
    c.parentNode = this;
    const i = this.children.indexOf(ref);
    this.children.splice(i < 0 ? this.children.length : i, 0, c);
    return c;
  }
  removeChild(c) { this.children = this.children.filter((x) => x !== c); c.parentNode = null; return c; }
  replaceChildren(...kids) { this.children.forEach((c) => { c.parentNode = null; }); this.children = []; kids.forEach((c) => this.appendChild(c)); }
  get firstChild() { return this.children[0] || null; }
  setAttribute(k, v) { this.attrs[k] = String(v); }
  getAttribute(k) { return k in this.attrs ? this.attrs[k] : null; }
  hasAttribute(k) { return k in this.attrs; }
  addEventListener(t, f) { (this.listeners[t] = this.listeners[t] || []).push(f); }
  fire(t, ev) { (this.listeners[t] || []).forEach((f) => f(Object.assign({ type: t, preventDefault() {}, stopPropagation() {} }, ev || {}))); }
  focus() {}
  get classList() { const el = this; return { contains: (c) => el.className.split(/\s+/).indexOf(c) >= 0 }; }
  get textContent() { return this.text + this.children.map((c) => c.textContent).join(""); }
  set textContent(v) { this.children = []; this.text = String(v); }
  set innerHTML(v) { throw new Error("innerHTML written"); }
  set outerHTML(v) { throw new Error("outerHTML written"); }
  insertAdjacentHTML() { throw new Error("insertAdjacentHTML called"); }
  all() { return [this].concat(...this.children.map((c) => c.all())); }
}

const html = new El("html");
if (snapshot) html.setAttribute("data-snapshot", "2026-12-10");
const body = new El("body");
html.appendChild(body);
const header = body.appendChild(new El("header"));
const banner = body.appendChild(new El("section"));
banner.id = "cap-banner";
const controls = body.appendChild(new El("section"));
controls.id = "controls";
const main = body.appendChild(new El("main"));
main.id = "doc";

const document = {
  documentElement: html,
  body,
  hidden: false,
  activeElement: null,
  createElement: (t) => new El(t),
  getElementById: (id) => html.all().find((e) => e.id === id) || null,
};

const posts = [];
let fetches = 0;
let statePolls = 0;
const STATES = ["c7\tsteward\t14:05:09\t\n", "c7\tsteward\t14:05:09\t\nc7\tdone\t14:05:30\t<b>Held</b>. Reserve beads wait.\n"];

function response(status, text) {
  return Promise.resolve({ ok: status >= 200 && status < 300, status, text: () => Promise.resolve(text),
    json: () => Promise.resolve(JSON.parse(text)) });
}

function fetch(url, opts) {
  fetches += 1;
  const u = String(url);
  if (opts && opts.method === "POST") {
    posts.push({ url: u, token: opts.headers["X-Framer-Token"], type: opts.headers["Content-Type"], body: JSON.parse(opts.body) });
    return response(200, JSON.stringify({ id: "c7", line: "c7\t-\t" + JSON.parse(opts.body).cmd }));
  }
  if (u.endsWith("/logs/viewer.token")) return response(200, "tok-1\n");
  if (u.endsWith("/inbox-state.tsv")) return response(200, STATES[Math.min(statePolls++, STATES.length - 1)]);
  return response(404, "");
}

const timers = [];
const ctx = {
  document,
  window: { addEventListener() {}, innerWidth: 1280 },
  location: { href: "http://localhost:1/.framer/viewer/index.html", hash: "#explore" },
  URL,
  fetch,
  JSON,
  Promise,
  setInterval: (f) => { timers.push(f); return timers.length; },
  clearInterval() {},
  setTimeout: (f) => { timers.push(f); return timers.length; },
  MutationObserver: class { observe() {} },
  console,
};
ctx.window.document = document;
vm.createContext(ctx);
vm.runInContext(src, ctx, { filename: "steward.js" });

const tick = () => new Promise((r) => setImmediate(r));
async function settle() { for (let i = 0; i < 20; i++) await tick(); }

(async () => {
  const box = document.getElementById("steward");
  const out = { box: !!box };
  if (box) {
    const all = box.all();
    const input = all.find((e) => e.tagName === "INPUT");
    const button = all.find((e) => e.tagName === "BUTTON");
    const status = all.find((e) => e.className.indexOf("steward-status") >= 0);
    const label = all.find((e) => e.className.indexOf("steward-label") >= 0);
    out.label = label ? label.textContent : null;
    let top = box;
    while (top.parentNode && top.parentNode !== body) top = top.parentNode;
    out.before_controls = body.children.indexOf(top) >= 0 && body.children.indexOf(top) < body.children.indexOf(controls) &&
      !controls.all().includes(box);
    input.value = 'test the parser "more" deeply; now';
    input.fire("keydown", { key: "Enter" });
    await settle();
    out.after_send = status.textContent;
    timers.forEach((f) => f());
    await settle();
    out.in_hand = status.textContent;
    timers.forEach((f) => f());
    await settle();
    out.reply = status.textContent;
    input.value = "!!! ;;";
    button.fire("click");
    await settle();
    out.empty_posts = posts.length;
  }
  out.posts = posts;
  out.fetches = fetches;
  process.stdout.write(JSON.stringify(out) + "\n");
})().catch((e) => { process.stdout.write(JSON.stringify({ error: String(e && e.stack || e) }) + "\n"); process.exit(1); });
