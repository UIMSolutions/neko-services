// Identity Directory web interface: sidebars, theme, search suggestions,
// password helpers and keyboard shortcuts. Plain JS, no build step.
(function () {
  "use strict";

  var body = document.body;
  var base = body.dataset.base || "/ui";
  var large = window.matchMedia("(min-width: 1200px)");
  var medium = window.matchMedia("(min-width: 992px)");

  function setPref(name, value) {
    document.cookie = name + "=" + encodeURIComponent(value) + "; path=" + base +
      "; max-age=31536000; SameSite=Lax" + (location.protocol === "https:" ? "; Secure" : "");
  }

  // ── sidebars ────────────────────────────────────────────────────────────
  function toggleLeft() {
    if (!medium.matches) {
      var menu = document.getElementById("sidebar-menu");
      if (menu && window.bootstrap) window.bootstrap.Collapse.getOrCreateInstance(menu).toggle();
      return;
    }
    var collapsed = body.classList.toggle("left-collapsed");
    setPref("ui_left", collapsed ? "1" : "0");
  }

  function toggleRight() {
    if (large.matches) {
      var open = body.classList.toggle("right-open");
      body.classList.remove("right-shown");
      setPref("ui_right", open ? "1" : "0");
    } else {
      body.classList.toggle("right-shown");
    }
  }

  document.addEventListener("click", function (e) {
    var t = e.target.closest("[data-toggle-sidebar]");
    if (t) {
      e.preventDefault();
      (t.dataset.toggleSidebar === "left" ? toggleLeft : toggleRight)();
      return;
    }
    var theme = e.target.closest("[data-theme-toggle]");
    if (theme) {
      var next = document.documentElement.getAttribute("data-bs-theme") === "dark" ? "light" : "dark";
      document.documentElement.setAttribute("data-bs-theme", next);
      document.documentElement.dataset.themePref = next;
      setPref("ui_theme", next);
      return;
    }
    var show = e.target.closest("[data-show-password]");
    if (show) {
      var input = document.querySelector(show.dataset.showPassword);
      if (input) {
        var visible = input.type === "password";
        input.type = visible ? "text" : "password";
        var icon = show.querySelector(".ti");
        if (icon) icon.className = "ti " + (visible ? "ti-eye-off" : "ti-eye");
      }
    }
  });

  // "auto" theme follows the operating system while the page is open
  window.matchMedia("(prefers-color-scheme: dark)").addEventListener("change", function (e) {
    if (document.documentElement.dataset.themePref === "auto")
      document.documentElement.setAttribute("data-bs-theme", e.matches ? "dark" : "light");
  });

  // ── header search suggestions (htmx fills #search-suggest) ─────────────
  var search = document.getElementById("header-search");
  var menu = document.getElementById("search-suggest");
  if (search && menu) {
    var showMenu = function () { menu.classList.toggle("show", search.value.trim().length > 0 && menu.children.length > 0); };
    document.body.addEventListener("htmx:afterSwap", function (e) { if (e.detail.target === menu) showMenu(); });
    search.addEventListener("focus", showMenu);
    search.addEventListener("input", function () { if (!search.value.trim()) menu.classList.remove("show"); });
    document.addEventListener("click", function (e) { if (!e.target.closest(".app-search")) menu.classList.remove("show"); });
    search.addEventListener("keydown", function (e) {
      if (e.key === "Escape") { menu.classList.remove("show"); search.blur(); }
      if (e.key === "ArrowDown") { var first = menu.querySelector("a.dropdown-item"); if (first) { e.preventDefault(); first.focus(); } }
    });
    menu.addEventListener("keydown", function (e) {
      var items = Array.prototype.slice.call(menu.querySelectorAll("a.dropdown-item"));
      var i = items.indexOf(document.activeElement);
      if (e.key === "ArrowDown" && i < items.length - 1) { e.preventDefault(); items[i + 1].focus(); }
      if (e.key === "ArrowUp") { e.preventDefault(); (i > 0 ? items[i - 1] : search).focus(); }
      if (e.key === "Escape") { menu.classList.remove("show"); search.focus(); }
    });
  }

  // ── keyboard shortcuts: "/" search, "[" navigation, "]" side panel ───────
  document.addEventListener("keydown", function (e) {
    if (e.ctrlKey || e.metaKey || e.altKey) return;
    var el = document.activeElement;
    if (el && (el.isContentEditable || /^(INPUT|TEXTAREA|SELECT)$/.test(el.tagName))) return;
    if (e.key === "/" && search) { e.preventDefault(); search.focus(); }
    else if (e.key === "[") { e.preventDefault(); toggleLeft(); }
    else if (e.key === "]") { e.preventDefault(); toggleRight(); }
    else if (e.key === "Escape" && body.classList.contains("right-shown")) body.classList.remove("right-shown");
  });

  // ── password form: strength meter and confirmation check ────────────────
  var form = document.querySelector("[data-password-form]");
  if (form) {
    var pw = form.querySelector("#pw-new");
    var confirm = form.querySelector("#pw-confirm");
    var meter = form.querySelector("#pw-strength");
    var labels = meter ? meter.dataset.labels.split("|") : [];
    var colors = ["bg-red", "bg-orange", "bg-yellow", "bg-green"];
    var rate = function (v) {
      if (!v) return -1;
      var classes = [/[a-z]/, /[A-Z]/, /[0-9]/, /[^A-Za-z0-9]/].filter(function (r) { return r.test(v); }).length;
      var score = (v.length >= 8 ? 1 : 0) + (v.length >= 12 ? 1 : 0) + (v.length >= 16 ? 1 : 0) + (classes >= 3 ? 1 : 0);
      if (/^(.)\1+$/.test(v) || v.length < 6) score = 0;
      return Math.min(3, Math.max(0, score - 1 + (classes === 4 ? 1 : 0)));
    };
    var update = function () {
      if (meter) {
        var s = rate(pw.value), bar = meter.querySelector(".progress-bar");
        bar.className = "progress-bar " + (s >= 0 ? colors[s] : "");
        bar.style.width = s < 0 ? "0%" : ((s + 1) * 25) + "%";
        bar.setAttribute("aria-valuenow", s < 0 ? 0 : (s + 1) * 25);
        meter.querySelector(".pw-strength-label").textContent = s < 0 ? "—" : labels[s];
      }
      confirm.setCustomValidity(confirm.value && confirm.value !== pw.value ? confirm.dataset.mismatch : "");
    };
    pw.addEventListener("input", update);
    confirm.addEventListener("input", update);
  }
})();
