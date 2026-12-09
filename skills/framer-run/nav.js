// Marks the report page's side nav link for the section in view (testFramer-9hl).
// export.py copies this file to tour/nav.js. The nav works with JS off.
// This only sets aria-current: on the section a nav link just opened while
// it's in view, else on the last section whose top
// has passed the top third of the screen.
(function () {
  "use strict";
  var links = [];
  document.querySelectorAll("nav.toc a[href^='#']").forEach(function (a) {
    var s = document.getElementById(a.getAttribute("href").slice(1));
    if (s) links.push([s, a]);
  });
  if (!links.length) return;
  var queued = false;
  function mark() {
    queued = false;
    var cur = null;
    links.forEach(function (p) { if (p[0].getBoundingClientRect().top < innerHeight / 3) cur = p; });
    // A short last section can't reach the top third, so the one its link opened wins while it's in view.
    links.forEach(function (p) {
      var t = p[0].getBoundingClientRect().top;
      if (location.hash === "#" + p[0].id && t > -10 && t < innerHeight / 2) cur = p;
    });
    links.forEach(function (p) {
      if (p === cur) p[1].setAttribute("aria-current", "location"); else p[1].removeAttribute("aria-current");
    });
  }
  addEventListener("scroll", function () {
    if (!queued) { queued = true; requestAnimationFrame(mark); }
  }, { passive: true });
  addEventListener("hashchange", mark);
  mark();
})();
