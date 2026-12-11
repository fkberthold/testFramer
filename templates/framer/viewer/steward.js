// The "Tell the run" box (testFramer-6w8.4): one line and Send, on every
// tab. It posts "say <words>" to the viewer's own server, which appends it
// to ../inbox.tsv. The desk hands it to the steward, a headless session
// that reads the run, acts through the rig's own commands and replies on
// the page. Under the box, the last line this box sent shows its state from
// ../inbox-state.tsv: sent, with the steward since HH:MM, then the reply.
//
// The reply is agent text, so this file builds DOM from text only. It
// never sets innerHTML.
(function () {
  "use strict";

  var DOCDIR = new URL("../", location.href);
  var POST_URL = new URL("inbox", DOCDIR);
  var POLL_MS = 3000;
  // A static export (testFramer-1mq.3) has no server to tell.
  if (document.documentElement.hasAttribute("data-snapshot")) return;
  var controls = document.getElementById("controls");
  if (!controls || !controls.parentNode) return;

  var token = null;
  // The last line this box sent, as {id, words}, until its reply shows.
  var last = null;

  function el(tag, cls, text) {
    var e = document.createElement(tag);
    if (cls) e.className = cls;
    if (text !== undefined) e.textContent = text;
    return e;
  }
  function str(v, n) { return typeof v === "string" ? v.slice(0, n) : ""; }

  // The server takes "say " then a letter or digit, then letters, digits,
  // spaces and .,:'?!/_+=@%#- up to 300 in all. A double quote or backtick
  // becomes an apostrophe and any other character a space.
  function words(s) {
    var w = String(s).replace(/["`]/g, "'").replace(/[^A-Za-z0-9 .,:'?!\/_+=@%#-]/g, " ").replace(/\s+/g, " ");
    w = w.replace(/^[^A-Za-z0-9]+/, "").trim();
    return w.slice(0, 300).trim();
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

  // ---- the box ----

  var wrap = el("div", "steward-wrap");
  wrap.style.maxWidth = "1180px";
  wrap.style.margin = "0 auto";
  wrap.style.padding = "8px 16px 0";
  var box = el("section", "cmd-panel steward-box");
  box.id = "steward";
  box.setAttribute("aria-label", "Tell the run");
  var row = el("div", "cmd-row");
  row.appendChild(el("strong", "steward-label", "Tell the run"));
  var span = el("span", "cmd-text");
  span.style.flex = "1";
  var input = el("input");
  input.type = "text";
  input.maxLength = 300;
  input.placeholder = "plain words, such as: test the parser more deeply";
  input.setAttribute("aria-label", "Tell the run");
  input.style.flex = "1";
  input.style.minWidth = "12em";
  var btn = el("button", "cmd", "Send");
  btn.type = "button";
  span.appendChild(input);
  span.appendChild(btn);
  row.appendChild(span);
  box.appendChild(row);
  var status = el("p", "steward-status muted");
  status.style.margin = "4px 0 0";
  status.hidden = true;
  box.appendChild(status);
  wrap.appendChild(box);
  controls.parentNode.insertBefore(wrap, controls);

  function show(text) {
    status.textContent = text;
    status.hidden = !text;
  }

  // The Ask panel takes the right side on a wide screen, as viewer.css
  // does for the doc and the commands.
  function fit() {
    var asking = document.body.classList.contains("asking") && (window.innerWidth || 0) >= 1100;
    wrap.style.marginRight = asking ? "460px" : "auto";
    wrap.style.marginLeft = asking ? "0" : "auto";
  }
  new MutationObserver(fit).observe(document.body, { attributes: true, attributeFilter: ["class"] });
  window.addEventListener("resize", fit);
  fit();

  function send() {
    var w = words(input.value);
    if (!w) { input.focus(); return; }
    btn.disabled = true;
    getToken().then(function (t) {
      if (!t) throw new Error("no viewer token, so the page can't send");
      return fetch(POST_URL, {
        method: "POST", cache: "no-store",
        headers: { "Content-Type": "application/json", "X-Framer-Token": t },
        body: JSON.stringify({ cmd: "say " + w })
      });
    }).then(function (r) {
      return r.json().catch(function () { return {}; }).then(function (j) {
        if (r.status === 403) token = null;
        if (!r.ok) throw new Error(str(j.error, 200) || "HTTP " + r.status);
        return j;
      });
    }).then(function (j) {
      input.value = "";
      last = { id: str(j.id, 20), words: w };
      show("Sent: " + w + ". Waiting for the steward.");
    }, function (e) {
      show("Not sent: " + (e.message || e));
    }).then(function () { btn.disabled = false; });
  }

  btn.addEventListener("click", function (e) { e.stopPropagation(); send(); });
  input.addEventListener("keydown", function (e) { if (e.key === "Enter") send(); });

  // ---- the state of the last line sent ----

  function poll() {
    if (!last || !last.id) return;
    var want = last;
    getText("inbox-state.tsv").then(function (text) {
      if (last !== want || text === null) return;
      var st = null;
      text.split("\n").forEach(function (line) {
        var f = line.split("\t");
        if (f[0] === want.id && f[1]) st = f;
      });
      if (!st) return;
      if (st[1] === "steward") show("With the steward since " + str(st[2], 8).slice(0, 5) + ".");
      else if (st[1] === "done") { show("The steward: " + (str(st[3], 300) || "done, no reply.")); last = null; }
      else if (st[1] === "seen") show("Seen. Waiting for the steward.");
    });
  }

  setInterval(function () { if (!document.hidden) poll(); }, POLL_MS);
})();
