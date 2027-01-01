/* Translation Hub console: sidebars, confirmations, dependent fields, local times. Loaded in the head. */
(function () {
  "use strict";
  var root = document.documentElement;
  var wide = window.matchMedia("(min-width: 1200px)");

  function read(key) { try { return localStorage.getItem(key); } catch (e) { return null; } }
  function store(key, value) { try { localStorage.setItem(key, value); } catch (e) { /* private mode */ } }

  // before the first paint: no jumping sidebars
  root.classList.toggle("left-collapsed", read("translation.left") === "collapsed");
  // a small screen would be covered by the right sidebar: open it on request only
  root.classList.toggle("right-collapsed", !wide.matches || read("translation.right") === "collapsed");

  function showState() {
    [["left", "left-collapsed"], ["right", "right-collapsed"]].forEach(function (s) {
      var collapsed = root.classList.contains(s[1]);
      document.querySelectorAll("[data-toggle-sidebar=" + s[0] + "]").forEach(function (b) {
        b.setAttribute("aria-expanded", String(!collapsed));
      });
    });
  }

  function toggle(side) {
    var collapsed = root.classList.toggle(side + "-collapsed");
    if (side === "left" || wide.matches) { store("translation." + side, collapsed ? "collapsed" : "open"); }
    showState();
  }

  function dependentFields(form) {
    form.querySelectorAll("[data-only-field]").forEach(function (box) {
      var other = form.elements[box.dataset.onlyField];
      var visible = !!other && box.dataset.onlyValue.split(",").indexOf(other.value) >= 0;
      box.hidden = !visible;
      box.querySelectorAll("input, select, textarea").forEach(function (c) { c.required = visible && box.dataset.needed === "true"; });
    });
  }

  // at least one box of a required group
  function requiredGroups(form) {
    form.querySelectorAll("[data-required-group]").forEach(function (group) {
      var boxes = group.querySelectorAll("input[type=checkbox]:not(:disabled)");
      if (boxes.length) {
        boxes[0].setCustomValidity(group.querySelector("input:checked") ? "" : group.dataset.requiredGroup);
      }
    });
  }

  // a CSV file holds one kind of record
  function csvNeedsResource(select) {
    var format = document.getElementById(select.dataset.jsonOnlyEmpty);
    format.querySelector("[value=csv]").disabled = select.value === "";
    if (select.value === "" && format.value === "csv") { format.value = "json"; }
  }

  function localTimes(parent) {
    parent.querySelectorAll("time[datetime]").forEach(function (t) {
      var d = new Date(t.dateTime);
      if (!isNaN(d)) { t.textContent = d.toLocaleString(root.lang, { dateStyle: "medium", timeStyle: "short" }); }
    });
  }

  function toast(message) {
    var area = document.getElementById("toasts");
    if (!area) { return; }
    var div = document.createElement("div");
    div.className = "alert alert-danger bg-white shadow";
    div.setAttribute("role", "alert");
    div.textContent = message;
    area.appendChild(div);
    setTimeout(function () { div.remove(); }, 7000);
  }

  document.addEventListener("DOMContentLoaded", function () {
    showState();
    localTimes(document);
    document.querySelectorAll("[data-json-only-empty]").forEach(csvNeedsResource);
    document.querySelectorAll("form").forEach(function (f) { dependentFields(f); requiredGroups(f); });
  });

  document.addEventListener("click", function (e) {
    var b = e.target.closest("[data-toggle-sidebar]");
    if (b) { toggle(b.dataset.toggleSidebar); }
  });

  document.addEventListener("keydown", function (e) {
    if (e.altKey && e.code === "BracketLeft") { e.preventDefault(); toggle("left"); }
    if (e.altKey && e.code === "BracketRight") { e.preventDefault(); toggle("right"); }
    if (e.key === "Escape" && !wide.matches && !root.classList.contains("right-collapsed")) { toggle("right"); }
  });

  document.addEventListener("change", function (e) {
    var input = e.target;
    if (input.hasAttribute("data-autosubmit")) { input.form.submit(); return; }
    if (input.dataset.jsonOnlyEmpty) { csvNeedsResource(input); }
    if (input.form) { dependentFields(input.form); requiredGroups(input.form); }
    if (input.type === "file" && input.dataset.max) {
      var tooLarge = input.files.length > 0 && input.files[0].size > Number(input.dataset.max);
      input.setCustomValidity(tooLarge ? input.dataset.tooLarge : "");
      input.reportValidity();
    }
  });

  document.addEventListener("submit", function (e) {
    var question = e.target.dataset.confirm;
    if (question && !window.confirm(question)) { e.preventDefault(); }
  });

  // the browser remembers which notifications were read; their ids are stable
  function readIds() {
    try { return JSON.parse(read("translation.read") || "[]"); } catch (e) { return []; }
  }

  function notificationState(markRead) {
    var panel = document.getElementById("panel-notifications");
    if (!panel) { return; }
    var notes = Array.prototype.slice.call(panel.querySelectorAll("[data-note]"));
    var ids = notes.map(function (n) { return n.dataset.note; });
    // forget the ids that are not listed any more
    var known = markRead ? ids : readIds().filter(function (id) { return ids.indexOf(id) >= 0; });
    if (notes.length || markRead) { store("translation.read", JSON.stringify(known)); }
    var unread = 0;
    notes.forEach(function (n) {
      var isRead = known.indexOf(n.dataset.note) >= 0;
      n.classList.toggle("fw-bold", !isRead);
      n.classList.toggle("text-secondary", isRead);
      if (!isRead) { unread += 1; }
    });
    var badge = document.getElementById("unread");
    badge.hidden = unread === 0;
    badge.textContent = String(unread);
    var button = panel.querySelector("[data-mark-read]");
    if (button) { button.hidden = unread === 0; }
  }

  document.addEventListener("click", function (e) {
    if (e.target.closest("[data-mark-read]")) { notificationState(true); }
  });

  document.addEventListener("htmx:afterSwap", function (e) {
    localTimes(e.target.parentNode || document);
    if (e.target.id === "panel-notifications") { notificationState(false); }
  });
  document.addEventListener("htmx:sendError", function () { toast(document.body.dataset.offline); });
  // HX-Trigger: {"console-error": "…"}
  document.addEventListener("console-error", function (e) { toast(e.detail.value); });
}());
