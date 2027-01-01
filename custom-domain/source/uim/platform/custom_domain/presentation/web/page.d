/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// What every page of the console knows: caller, rights, language, CSRF
/// token, and everything the Diet templates need to format values.
module uim.platform.custom_domain.presentation.web.page;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.infrastructure.configuration;
import uim.platform.custom_domain.ports;
import uim.platform.custom_domain.presentation;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

/// One entry of the left sidebar.
struct NavItem {
  string href;
  string icon;
  string label; /// text key
  string key; /// matched against WebPage.active
}

struct NavGroup {
  string label; /// text key
  NavItem[] items;
}

/// A formatted value of a table or a fact list.
struct CellView {
  string kind = "text"; /// text, badge, badges, bool, time, link, secret
  string text;
  string sub;
  string css; /// badge color
  string href;
  string[] texts; /// badges
  bool flag;
}

struct RowView {
  string href;
  CellView[] cells;
}

struct FactView {
  string label;
  CellView value;
}

struct OptionView {
  string value;
  string text;
  bool selected;
}

struct FieldView {
  string name;
  string label;
  string type;
  string value;
  string hint;
  string onlyField;
  string onlyValue;
  OptionView[] options;
  bool required;
  bool disabled;
}

struct KpiView {
  string label;
  string value;
  string sub;
  string icon;
  string href;
  string css;
}

struct QuotaView {
  string label;
  string text;
  string href;
  long used;
  long limit; /// 0 = unlimited
}

struct RelatedRow {
  string href;
  string title;
  string status;
}

struct RelatedView {
  string title;
  string createUrl;
  string createLabel;
  RelatedRow[] rows;
}

class WebPage {
  string base = "/ui";
  string assets; /// revision of the static files
  string path = "/ui"; /// path and query of the request
  string lang = fallbackLanguage;
  string title; /// formatted title
  string active; /// key of the active NavItem
  string help; /// text key of the help in the right sidebar
  string mode = "jwt";
  bool isProvider;
  bool enforced = true; /// false in open mode: every right
  RequestContext context;
  UserAccount account; /// built-in login only
  string csrf;
  string flash;
  string flashKind = "success"; /// success, danger, warning, info
  string version_; /// of the service
  string storage;
  string service; /// operating mode: server, desktop

  string t(string key, const string[] args...) const {
    return renderMessage(lang, key, args);
  }

  /// "x86_64 · D, vibe.d · …"
  static string architecture() {
    version (X86_64)
      enum processor = "x86_64";
    else version (AArch64)
      enum processor = "arm64";
    else
      enum processor = "";
    return (processor.length ? processor ~ " · " : "") ~ "D, vibe.d, Tabler, htmx · Ports & Adapters";
  }

  bool can(string scope_) const {
    return !enforced || context.hasScope(scope_);
  }

  Caller caller() const {
    return enforced ? Caller.withScopes(context.actor, context.scopes) : Caller.system(context.actor);
  }

  TenantId tenantId() const {
    return TenantId(context.tenantId);
  }

  /// Is the resource available to the caller in this mode?
  bool sees(const UiResource r) const {
    return can(r.readScope) && (!r.localLogin || (mode != "xsuaa" && !isDesktop)) && (!r.providerOnly || isProvider);
  }

  /// One user on the own computer: no login, users, roles and tenants.
  bool isDesktop() const {
    return mode == desktopMode;
  }

  /// The name of a language in itself.
  string languageName(string code) const {
    return nativeLanguageName(code);
  }

  string user() const {
    return context.actor;
  }

  string tenant() const {
    return context.tenantId;
  }

  string displayName() const {
    return account.displayName.length ? account.displayName : context.userName.length ? context.userName : user;
  }

  string initials() const {
    import std.range : take;
    import std.uni : toUpper;

    string r;
    foreach (word; displayName.split(" ").filter!(w => w.length > 0).take(2))
      r ~= word.take(1).to!string;
    return r.length ? r.toUpper : "?";
  }

  const(string)[] roles() const {
    return account.roles;
  }

  string[] languages() const {
    return supportedLanguages.dup;
  }

  string[] allScopes() const {
    return knownScopes;
  }

  /// The rights of the built-in administrator role never change.
  bool isFixed(const Role r) const {
    return r.id.value == administratorRole;
  }

  /// The sidebar entries the caller may see.
  NavGroup[] navigation() const {
    auto groups = [NavGroup("", [NavItem(base, "layout-dashboard", "nav.overview", "overview")])];
    foreach (r; uiResources) {
      if (!sees(r))
        continue;
      if (groups[$ - 1].label != "group." ~ r.group)
        groups ~= NavGroup("group." ~ r.group);
      groups[$ - 1].items ~= NavItem(listUrl(r.key), r.icon, "nav." ~ r.key, r.key);
      if (r.key == "roles")
        groups[$ - 1].items ~= NavItem(base ~ "/rights", "lock", "nav.rights", "rights");
    }
    if (can(readScope)) {
      if (groups[$ - 1].label != "group.admin")
        groups ~= NavGroup("group.admin");
      groups[$ - 1].items ~= NavItem(base ~ "/data", "database", "nav.data", "data");
      groups[$ - 1].items ~= NavItem(base ~ "/settings", "settings", "nav.settings", "settings");
    }
    return groups;
  }

  string listUrl(string key) const {
    return base ~ "/o/" ~ key;
  }

  string objectUrl(string key, string id) const {
    return base ~ "/o/" ~ key ~ "/" ~ url(id);
  }

  /// Page of a search hit or notification target ("instance"), the list
  /// without an id, "" if there is none for the caller.
  string typeUrl(string type, string id) const {
    auto r = uiResourceOfType(type);
    return r is null || !sees(*r) ? "" : id.length ? objectUrl(r.key, id) : listUrl(r.key);
  }

  string typeText(string type) const {
    auto r = uiResourceOfType(type);
    return r is null ? type : t("term." ~ r.term);
  }

  /// URL encoded path segment or query value.
  string url(string value) const @trusted {
    import std.uri : encodeComponent;

    return encodeComponent(value);
  }

  /// URL of a static file.
  string asset(string file) const {
    return base ~ "/assets/" ~ file ~ "?v=" ~ assets;
  }

  /// Markup of an icon of the sprite. Only for constant names.
  string icon(string name, string css = "") const {
    return `<svg class="icon ` ~ css ~ `" aria-hidden="true"><use href="` ~ asset("icons.svg") ~ `#` ~ name ~ `"/></svg>`;
  }

  /// The translated value of an enumeration, or the value.
  string enumText(string value, string prefix = "enum.") const {
    static immutable string[string] names = [
      "cloudFoundry": "Cloud Foundry", "kyma": "Kyma", "neo": "Neo", "rsa2048": "RSA 2048", "rsa4096": "RSA 4096",
      "ecdsaP256": "ECDSA P-256", "ecdsaP384": "ECDSA P-384", "tls1_0": "TLS 1.0", "tls1_1": "TLS 1.1", "tls1_2": "TLS 1.2",
      "tls1_3": "TLS 1.3", "aRecord": "A", "aaaaRecord": "AAAA", "cnameRecord": "CNAME", "txtRecord": "TXT", "mxRecord": "MX"
    ];
    return hasMessage(prefix ~ value) ? t(prefix ~ value) : names.get(value, value);
  }

  /// For the templates, which see no Phobos.
  static bool has(const string[] list, string value) {
    return list.canFind(value);
  }

  static string join(const string[] list) {
    import std.array : join;

    return list.join(", ");
  }

  string size(long bytes) const {
    return formatBytes(bytes);
  }

  /// 1234567 → "1.2 MB".
  static string formatBytes(long bytes) {
    static immutable units = ["B", "kB", "MB", "GB"];
    double v = bytes;
    size_t u;
    while (v >= 1000 && u + 1 < units.length) {
      v /= 1000;
      u++;
    }
    return u == 0 || v == cast(long) v ? "%d %s".format(cast(long) v, units[u]) : "%.1f %s".format(v, units[u]);
  }

  /// std time → ISO 8601 for <time>; the browser shows it in the local time zone.
  string iso(long stdTime) const {
    return isoTimeText(stdTime);
  }

  static string statusColor(string status) {
    switch (status) {
    case "active", "validated", "healthy":
      return "bg-green-lt";
    case "failed", "error", "expired", "revoked", "critical":
      return "bg-red-lt";
    case "suspended", "warning", "deactivated":
      return "bg-orange-lt";
    case "pending", "info":
      return "bg-blue-lt";
    default:
      return "bg-secondary-lt";
    }
  }

  static string scopeColor(string scope_) {
    switch (scope_) {
    case adminScope:
      return "bg-red-lt";
    case writeScope:
      return "bg-blue-lt";
    default:
      return "bg-green-lt";
    }
  }
}

///
unittest {
  auto p = new WebPage;
  p.context.scopes = [readScope];
  p.account.displayName = "Özge Ünal Kaya";
  assert(p.initials == "ÖÜ");
  bool shows(string key) {
    return p.navigation.any!(g => g.items.any!(i => i.key == key));
  }

  assert(shows("domains") && shows("data") && !shows("users") && !shows("rights"));
  assert(p.typeUrl("user", "ada") == "" && p.typeUrl("domain", "d 1") == "/ui/o/domains/d%201" && p.typeUrl("", "") == "");
  p.context.scopes = knownScopes;
  assert(shows("users") && shows("rights") && !shows("tenants"));
  p.isProvider = true;
  assert(shows("tenants"));
  p.mode = "xsuaa"; // users and roles are maintained in SAP BTP
  assert(!shows("users") && !shows("rights") && shows("audit") && shows("tenants"));
  p.mode = desktopMode;
  p.isProvider = false;
  assert(!shows("users") && !shows("tenants") && shows("audit"));
  p.lang = "de";
  assert(p.enumText("active") == "Aktiv" && p.enumText("galaxy") == "galaxy" && p.enumText("tls1_2") == "TLS 1.2" && p.iso(0) == "");
  assert(WebPage.formatBytes(999) == "999 B" && WebPage.formatBytes(64_000_000) == "64 MB" && WebPage.formatBytes(1_250_000) == "1.2 MB");
}
