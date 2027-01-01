// Sidebars, theme and table density. Everything else is htmx and Tabler.
(function () {
  "use strict";
  var root = document.documentElement;
  function load(key) { try { return localStorage.getItem("al." + key); } catch (e) { return null; } }
  function save(key, value) { try { localStorage.setItem("al." + key, value); } catch (e) { /* private mode */ } }
  function small() { return window.matchMedia("(max-width: 991px)").matches; }

  function apply(key, on) {
    if (key === "dark") root.setAttribute("data-bs-theme", on ? "dark" : "light");
    else root.classList.toggle(key + "-open", on);
    document.querySelectorAll("[data-toggle='" + key + "']").forEach(function (b) {
      if (b.hasAttribute("aria-controls")) b.setAttribute("aria-expanded", String(on));
    });
  }
  function isOn(key) { return key === "dark" ? root.getAttribute("data-bs-theme") === "dark" : root.classList.contains(key + "-open"); }
  function set(key, on) { apply(key, on); if (!(key === "nav" && small())) save(key, on ? "1" : "0"); }

  function wanted(key) {
    if (key === "nav" && small()) return false;
    var stored = load(key);
    if (stored !== null) return stored === "1";
    return key === "nav" || (key === "dark" && window.matchMedia("(prefers-color-scheme: dark)").matches);
  }
  function restore() {
    ["nav", "panel", "dark", "compact"].forEach(function (key) { apply(key, wanted(key)); });
    document.querySelectorAll("[data-setting]").forEach(function (i) { i.checked = isOn(i.dataset.setting); });
  }

  restore(); // before the first paint
  document.addEventListener("DOMContentLoaded", restore);
  document.addEventListener("click", function (e) {
    var b = e.target.closest("[data-toggle]");
    if (b) set(b.dataset.toggle, !isOn(b.dataset.toggle));
  });
  document.addEventListener("change", function (e) {
    if (e.target.matches("[data-setting]")) set(e.target.dataset.setting, e.target.checked);
  });
  document.addEventListener("htmx:afterSwap", function (e) {
    if (e.target.id === "inspector") set("panel", true);
  });
  document.addEventListener("htmx:afterSettle", function (e) {
    if (e.target === document.body) restore(); // a boosted link replaced the page
  });
})();
