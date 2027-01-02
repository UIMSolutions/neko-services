/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// View model of the web interface: everything the layout (header, both
/// sidebars, user panel) needs on every page, plus formatting helpers.
module neko.services.directory.presentation.web.page;

import std.conv : to;
import std.datetime.systime : Clock, SysTime;
import std.datetime.timezone : UTC;
import std.format : format;
import neko.services.directory.ports.usecases.web_portal;
import neko.services.directory.presentation.web.i18n;

@safe:

/// Browser settings (cookies), applied before the first paint.
struct WebPreferences {
  string language = defaultWebLanguage;
  string theme = "auto"; /// light | dark | auto
  bool leftCollapsed;
  bool rightOpen = true;
}

struct WebPage {
  Translator tr;
  string base; /// mount path, e.g. "/ui"
  string fioriUrl; /// link to the Fiori administration ("" = hidden)
  string title;
  string active; /// navigation key of the current page
  string returnPath; /// current URL, for the language switch
  WebPreferences prefs;
  WebAccount user;
  string csrf;
  WebNotification[] notifications; /// newest first (header dropdown, right sidebar)
  long seenUntil; /// notifications up to this std time are read
  string ok; /// success message (translated)
  string err; /// error message (translated)
  string errDetail; /// detail from the use case (English)
  string searchQuery;

  // ── texts ─────────────────────────────────────────────────────────────

  string t(string key) const {
    return tr.t(key);
  }

  string tf(Args...)(string key, Args args) const {
    return tr.tf(key, args);
  }

  string lang() const {
    return tr.language;
  }

  // ── urls ──────────────────────────────────────────────────────────────

  string url(string path = "/") const {
    return base ~ path;
  }

  string langUrl(string code) const {
    import vibe.textfilter.urlencode : urlEncode;

    return base ~ "/lang/" ~ code ~ "?back=" ~ urlEncode(returnPath);
  }

  string searchUrl(string query) const {
    import vibe.textfilter.urlencode : urlEncode;

    return base ~ "/search?q=" ~ urlEncode(query);
  }

  /// Result on the search page (anchor of its card).
  string hitUrl(const WebSearchHit hit) const {
    return searchUrl(searchQuery) ~ "#" ~ hitAnchor(hit);
  }

  static string hitAnchor(const WebSearchHit hit) {
    return hit.kind ~ "-" ~ hit.id;
  }

  /// Supported languages: [code, native name].
  static immutable(string[2])[] languages() {
    return webLanguages;
  }

  // ── layout state ──────────────────────────────────────────────────────

  bool signedIn() const {
    return !user.isNull;
  }

  /// data-bs-theme of <html>; "auto" is resolved by a script in <head>.
  string themeAttr() const {
    return prefs.theme == "dark" ? "dark" : "light";
  }

  string bodyClass() const {
    string c = "layout-fluid";
    if (prefs.leftCollapsed)
      c ~= " left-collapsed";
    if (prefs.rightOpen)
      c ~= " right-open";
    return c;
  }

  string navClass(string key) const {
    return active == key ? "nav-item active" : "nav-item";
  }

  /// hx-headers value: htmx POSTs carry the CSRF token in a header.
  string csrfHeaders() const {
    return `{"X-CSRF-Token":"` ~ csrf ~ `"}`;
  }

  // ── notifications ─────────────────────────────────────────────────────

  size_t unread() const {
    size_t n;
    foreach (item; notifications)
      if (item.at > seenUntil)
        n++;
    return n;
  }

  bool isUnread(const WebNotification n) const {
    return n.at > seenUntil;
  }

  string notificationText(const WebNotification n) const {
    auto key = "notif." ~ cast(string) n.kind;
    return n.kind == WebNotificationKind.groupJoined || n.kind == WebNotificationKind.groupLeft
      ? tf(key, n.subject) : t(key);
  }

  static string notificationIcon(const WebNotification n) {
    final switch (n.kind) with (WebNotificationKind) {
    case signIn:
      return "ti-login-2";
    case signInFailed:
      return "ti-alert-triangle";
    case passwordChanged:
    case passwordReset:
      return "ti-key";
    case passwordExpired:
      return "ti-clock-exclamation";
    case locked:
      return "ti-lock";
    case unlocked:
      return "ti-lock-open";
    case groupJoined:
      return "ti-users-plus";
    case groupLeft:
      return "ti-users-minus";
    case profileUpdated:
      return "ti-user-edit";
    case other:
      return "ti-bell";
    }
  }

  /// tabler colour name (bg-*, text-*).
  static string notificationColor(const WebNotification n) {
    final switch (n.kind) with (WebNotificationKind) {
    case signIn:
    case unlocked:
      return "green";
    case signInFailed:
    case locked:
      return "red";
    case passwordChanged:
    case passwordReset:
    case passwordExpired:
      return "orange";
    case groupJoined:
    case groupLeft:
    case profileUpdated:
      return "azure";
    case other:
      return "secondary";
    }
  }

  // ── formatting ────────────────────────────────────────────────────────

  /// "Dec 4, 2026, 10:15 UTC" / "04.12.2026, 10:15 UTC"; 0 → "never".
  string dateTime(long stdTime) const {
    if (stdTime <= 0)
      return t("dashboard.never");
    try {
      auto d = SysTime(stdTime, UTC());
      static immutable months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"];
      return lang == "de"
        ? format("%02d.%02d.%04d, %02d:%02d UTC", d.day, cast(int) d.month, d.year, d.hour, d.minute)
        : format("%s %d, %04d, %02d:%02d UTC", months[d.month - 1], d.day, d.year, d.hour, d.minute);
    } catch (Exception) {
      return "";
    }
  }

  /// "5 min ago" / "vor 5 Min."
  string ago(long stdTime) const {
    if (stdTime <= 0)
      return t("dashboard.never");
    auto seconds = (Clock.currStdTime - stdTime) / 10_000_000;
    if (seconds < 60)
      return t("time.justNow");
    if (seconds < 3600)
      return tf("time.minutes", seconds / 60);
    if (seconds < 86_400)
      return tf("time.hours", seconds / 3600);
    if (seconds < 2 * 86_400)
      return t("time.day");
    if (seconds < 7 * 86_400)
      return tf("time.days", seconds / 86_400);
    return dateTime(stdTime);
  }

  string statusText() const {
    return t("status." ~ user.status);
  }

  string statusColor() const {
    switch (user.status) {
    case "active":
      return "green";
    case "locked":
      return "red";
    case "inactive":
      return "secondary";
    default:
      return "yellow";
    }
  }

  string languageName(string code) const {
    foreach (l; webLanguages)
      if (l[0] == code)
        return l[1];
    return code.length ? code : t("profile.notSet");
  }

  string orDash(string value) const {
    return value.length ? value : t("profile.notSet");
  }
}

///
unittest {
  WebPage p;
  p.tr = Translator("de");
  p.base = "/ui";
  p.returnPath = "/ui/profile?x=1";
  assert(p.langUrl("en") == "/ui/lang/en?back=%2Fui%2Fprofile%3Fx%3D1");
  p.prefs.leftCollapsed = true;
  p.prefs.rightOpen = false;
  assert(p.bodyClass == "layout-fluid left-collapsed");

  auto t0 = SysTime.fromISOExtString("2026-12-04T10:15:00Z").stdTime;
  assert(p.dateTime(t0) == "04.12.2026, 10:15 UTC");
  p.tr = Translator("en");
  assert(p.dateTime(t0) == "Dec 4, 2026, 10:15 UTC");

  p.notifications = [WebNotification("1", WebNotificationKind.groupJoined, "Admins", "", "", t0)];
  assert(p.notificationText(p.notifications[0]) == "Added to group Admins");
  assert(p.unread == 1);
  p.seenUntil = t0;
  assert(p.unread == 0);
}
