/* UIM Portal shell behaviour. Loaded synchronously in <head>: it restores the
   sidebar state on <html> before the body is painted, then wires the toggles
   with event delegation, so it keeps working after htmx swaps the body. */
(function () {
  "use strict";
  var root = document.documentElement;
  var KEY = { left: "portal.left", right: "portal.right" };
  var mobile = window.matchMedia("(max-width: 991.98px)");

  function load(side) {
    try { return localStorage.getItem(KEY[side]); } catch (e) { return null; }
  }
  function save(side, value) {
    try { localStorage.setItem(KEY[side], value); } catch (e) { /* private mode */ }
  }

  // Restore without animation
  root.classList.add("no-anim");
  if (load("left") === "collapsed") root.classList.add("left-collapsed");
  if (load("right") === "collapsed") root.classList.add("right-collapsed");
  window.addEventListener("DOMContentLoaded", function () {
    syncAria();
    requestAnimationFrame(function () { root.classList.remove("no-anim"); });
  });

  function isOpen(side) {
    return mobile.matches ? root.classList.contains(side + "-open") : !root.classList.contains(side + "-collapsed");
  }

  function toggle(side) {
    if (mobile.matches) {
      var other = side === "left" ? "right" : "left";
      root.classList.remove(other + "-open");
      root.classList.toggle(side + "-open");
      if (root.classList.contains(side + "-open")) {
        var panel = document.getElementById("portal-" + side);
        var focusable = panel && panel.querySelector("a, button, input, select, textarea");
        if (focusable) focusable.focus();
      }
    } else {
      var collapsed = root.classList.toggle(side + "-collapsed");
      save(side, collapsed ? "collapsed" : "open");
    }
    syncAria();
  }

  function closeDrawers() {
    root.classList.remove("left-open", "right-open");
    syncAria();
  }

  function syncAria() {
    ["left", "right"].forEach(function (side) {
      document.querySelectorAll('[data-portal-toggle="' + side + '"]').forEach(function (b) {
        b.setAttribute("aria-expanded", isOpen(side) ? "true" : "false");
      });
    });
  }

  document.addEventListener("click", function (e) {
    var t = e.target.closest("[data-portal-toggle]");
    if (t) { e.preventDefault(); toggle(t.getAttribute("data-portal-toggle")); return; }
    if (e.target.closest("[data-portal-close]")) { closeDrawers(); return; }
    // Following a link inside a drawer closes it
    if (mobile.matches && e.target.closest(".portal-sidebar a")) closeDrawers();
  });

  // "Select all" per row of the rights matrix
  document.addEventListener("change", function (e) {
    var row = e.target.getAttribute && e.target.getAttribute("data-portal-row");
    if (!row) return;
    document.querySelectorAll('[data-portal-row-item="' + row + '"]').forEach(function (cb) {
      if (!cb.disabled) cb.checked = e.target.checked;
    });
  });

  // Shortcuts: [ and ] toggle the sidebars, Escape closes the drawers
  document.addEventListener("keydown", function (e) {
    if (e.key === "Escape") { closeDrawers(); return; }
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    var tag = (e.target.tagName || "").toLowerCase();
    if (tag === "input" || tag === "textarea" || tag === "select" || e.target.isContentEditable) return;
    if (e.key === "[") { e.preventDefault(); toggle("left"); }
    else if (e.key === "]") { e.preventDefault(); toggle("right"); }
  });

  mobile.addEventListener("change", function () { closeDrawers(); });
  document.addEventListener("htmx:afterSettle", syncAria);
  document.addEventListener("htmx:beforeRequest", function () { if (mobile.matches) closeDrawers(); });
})();
