/* NEKO Database console: sidebars, theme, dialogs and confirmations. Everything else is rendered by the server; htmx swaps
   the pages. All listeners are on the document, so they survive a swap. Texts come from data attributes, translated. */
(function () {
  "use strict";
  if (window.hdbConsole) { return; } // htmx may see the script again
  window.hdbConsole = true;
  var root = document.documentElement;
  var wide = window.matchMedia("(min-width: 1200px)");
  var byId = function (id) { return document.getElementById(id); };

  function read(key) { try { return localStorage.getItem(key); } catch (e) { return null; } }
  function store(key, value) { try { localStorage.setItem(key, value); } catch (e) { /* private mode */ } }

  // ── before the first paint: theme and sidebars ──
  function applyTheme() {
    var choice = read("hdb.theme") || "auto";
    var dark = choice === "dark" || (choice === "auto" && window.matchMedia("(prefers-color-scheme: dark)").matches);
    root.setAttribute("data-bs-theme", dark ? "dark" : "light");
  }
  applyTheme();
  window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", applyTheme);
  root.classList.toggle("left-collapsed", read("hdb.left") === "collapsed");
  // a small screen would be covered by the right sidebar: it opens on request only
  root.classList.toggle("right-collapsed", !wide.matches || read("hdb.right") === "collapsed");

  function showState() {
    ["left", "right"].forEach(function (side) {
      document.querySelectorAll("[data-toggle-sidebar=" + side + "]").forEach(function (b) {
        b.setAttribute("aria-expanded", String(!root.classList.contains(side + "-collapsed")));
      });
    });
    document.querySelectorAll("[data-theme-choice]").forEach(function (b) {
      b.setAttribute("aria-pressed", String(b.dataset.themeChoice === (read("hdb.theme") || "auto")));
      b.classList.toggle("active", b.dataset.themeChoice === (read("hdb.theme") || "auto"));
    });
  }

  function toggle(side) {
    var collapsed = root.classList.toggle(side + "-collapsed");
    if (side === "left" || wide.matches) { store("hdb." + side, collapsed ? "collapsed" : "open"); }
    showState();
  }

  function localTimes(parent) {
    parent.querySelectorAll("time[datetime]").forEach(function (t) {
      var d = new Date(t.dateTime);
      if (t.dateTime && !isNaN(d)) {
        t.title = t.dateTime;
        t.textContent = d.toLocaleString(root.lang, { dateStyle: "medium", timeStyle: "short" });
      }
    });
  }

  function toast(message) {
    var div = document.createElement("div");
    div.className = "alert alert-danger bg-surface shadow";
    div.setAttribute("role", "alert");
    div.textContent = message;
    byId("toasts").appendChild(div);
    setTimeout(function () { div.remove(); }, 7000);
  }

  // ── dialogs ──
  function show(id) { window.tabler.Modal.getOrCreateInstance(byId(id)).show(); }

  function setNull(form, index, isNull) {
    form.querySelector('[data-null="' + index + '"]').checked = isNull;
    form.querySelector('[data-field="' + index + '"]').disabled = isNull;
  }

  // inserting (values is null) and editing share a dialog
  function openRow(values, match) {
    var form = byId("row-form");
    var editing = values !== null;
    var title = byId("row-title");
    form.action = editing ? form.dataset.update : form.dataset.insert;
    byId("row-match").value = match || "";
    title.textContent = editing ? title.dataset.edit : title.dataset.add;
    byId("row-duplicate-note").hidden = !editing;
    form.querySelectorAll("[data-field]").forEach(function (field) {
      var value = editing ? values[Number(field.dataset.field)] : "";
      field.value = value === null ? "" : value;
      setNull(form, field.dataset.field, value === null);
    });
    show("row-modal");
  }

  // [data-fill='{"field": "value"}'] opens the dialog [data-dialog] with these values
  function openFilled(button) {
    var modal = byId(button.dataset.dialog);
    var form = modal.querySelector("form");
    var values = JSON.parse(button.dataset.fill || "{}");
    form.reset();
    if (button.dataset.action) { form.action = button.dataset.action; }
    var title = modal.querySelector(".modal-title");
    if (button.dataset.title) { title.textContent = button.dataset.title; }
    Object.keys(values).forEach(function (name) {
      form.querySelectorAll('[name="' + name + '"]').forEach(function (field) {
        if (field.type === "checkbox") {
          field.checked = Array.isArray(values[name]) ? values[name].indexOf(field.value) >= 0 : Boolean(values[name]);
        } else {
          field.value = values[name];
        }
      });
    });
    form.querySelectorAll("[data-key]").forEach(function (field) { field.readOnly = Boolean(button.dataset.editing); });
    show(button.dataset.dialog);
  }

  document.addEventListener("click", function (e) {
    var b = e.target.closest("button, a");
    if (!b) { return; }
    if (b.dataset.toggleSidebar) { toggle(b.dataset.toggleSidebar); }
    if (b.dataset.themeChoice) { store("hdb.theme", b.dataset.themeChoice); applyTheme(); showState(); }
    if (b.dataset.dialog) { openFilled(b); }
    if (b.dataset.rowInsert) { openRow(null, ""); }
    if (b.dataset.rowEdit) {
      var json = b.closest("tr").dataset.values;
      openRow(JSON.parse(json), json);
    }
    if (b.dataset.addRow) {
      var list = byId(b.dataset.addRow);
      var row = list.firstElementChild.cloneNode(true);
      row.querySelectorAll("input").forEach(function (i) { i.value = ""; });
      list.appendChild(row);
      row.querySelector("input").focus();
    }
    if (b.dataset.removeRow) {
      var line = b.closest("[data-row]");
      if (line.parentElement.children.length > 1) { line.remove(); }
    }
    if (b.dataset.ask) {
      var input = byId("assistant-input");
      input.value = b.dataset.ask;
      input.form.requestSubmit();
    }
  });

  document.addEventListener("keydown", function (e) {
    if (e.altKey && e.code === "BracketLeft") { e.preventDefault(); toggle("left"); }
    if (e.altKey && e.code === "BracketRight") { e.preventDefault(); toggle("right"); }
    if (e.target.id === "sql-input" && e.key === "Enter" && (e.ctrlKey || e.metaKey)) {
      e.preventDefault();
      e.target.form.requestSubmit();
    }
  });

  document.addEventListener("change", function (e) {
    var target = e.target;
    if (target.dataset.null !== undefined) { setNull(target.form, target.dataset.null, target.checked); }
    if (target.hasAttribute("data-autosubmit")) { target.form.requestSubmit(); }
  });

  // in the capture phase: the question comes before htmx sends the form
  document.addEventListener("submit", function (e) {
    var d = e.target.dataset;
    var cancel = Boolean(d.confirm) && !window.confirm(d.confirm);
    if (!cancel && d.confirmName) { cancel = window.prompt(d.confirmPrompt) !== d.confirmName; }
    if (cancel) { e.preventDefault(); e.stopPropagation(); }
  }, true);

  // ── htmx ──
  document.addEventListener("htmx:beforeSwap", function (e) {
    if (e.detail.target !== document.body) { return; }
    document.querySelectorAll(".modal.show").forEach(function (m) { window.tabler.Modal.getInstance(m).dispose(); });
    document.querySelectorAll(".modal-backdrop").forEach(function (b) { b.remove(); });
    document.body.classList.remove("modal-open");
    document.body.removeAttribute("style");
  });
  // htmx keeps the address a form had when the page came; the dialogs for rows, roles and passwords set it on opening
  document.addEventListener("htmx:configRequest", function (e) {
    var action = e.detail.elt.tagName === "FORM" && e.detail.elt.getAttribute("action");
    if (action && e.detail.verb === "post") { e.detail.path = action; }
  });
  document.addEventListener("htmx:afterSwap", function (e) { showState(); localTimes(e.detail.target.parentNode || document); });
  document.addEventListener("htmx:sendError", function () { toast(document.body.dataset.offline); });
  document.addEventListener("DOMContentLoaded", function () { showState(); localTimes(document); });
}());
