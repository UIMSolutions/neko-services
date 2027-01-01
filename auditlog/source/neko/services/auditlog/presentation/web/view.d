/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.presentation.web.view;

import std.array : appender;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import neko.service;
import neko.services.auditlog.domain;
import neko.services.auditlog.ports;
import neko.services.auditlog.application.dtos;
import neko.services.auditlog.infrastructure.configuration;
import neko.services.auditlog.presentation.http;
import neko.services.auditlog.presentation.i18n;
import neko.services.auditlog.presentation.rest;
import neko.services.auditlog.presentation.web;

@safe:

/// What every template can use.
struct View {
  Translator t;
  Caller caller;
  string title;
  string active; /// path of the current menu entry
  string mode; /// "server" or "desktop"
  string storage;
  string odataPath;
  string notice;
  string error;

  bool may(Permission p) const {
    return caller.may(p);
  }

  bool canLogout() const {
    return caller.authMethod == "session";
  }

  string initials() const {
    auto name = caller.displayName;
    return name.length ? name.to!dstring[0 .. 1].to!string.toUpper : "?";
  }

  NavItem[] navigation() const {
    return [
      NavItem("/", "Overview", "layout-dashboard", may(Permission.logsRead)),
      NavItem("/logs", "Audit log", "list-details", may(Permission.logsRead)),
      NavItem("/security-events", "Security events", "shield-lock", may(Permission.logsRead)),
      NavItem("/data-access", "Data access", "eye", may(Permission.logsRead)),
      NavItem("/config-changes", "Configuration changes", "history", may(Permission.logsRead)),
      NavItem("/retention", "Retention", "clock", may(Permission.settingsRead)),
      NavItem("/settings", "Audit settings", "settings", may(Permission.settingsRead)),
      NavItem("/data", "Import, export, backup", "database", may(Permission.dataExport)
          || may(Permission.dataImport) || may(Permission.backupCreate) || may(Permission.backupRestore)),
      NavItem("/users", "Users and roles", "users", may(Permission.usersManage)),
      NavItem("/tenants", "Tenants", "building", may(Permission.tenantsManage)),
    ].filter!(n => n.visible).array;
  }
}

struct NavItem {
  string path;
  string label;
  string icon;
  bool visible;
}

struct Cell {
  string text;
  string color; /// Tabler color of a badge; "" for plain text
  bool isLabel; /// a fixed word to translate, not user data
}

struct Row {
  string id;
  Cell[] cells;
}

/// A list page.
struct Table {
  string collection; /// for the details panel
  string path;
  string[] headers;
  Row[] rows;
  size_t total;
  size_t page; /// from 0
  bool hasNext;
  bool filterable;
  string category;
  string from;
  string to;

  string pageLink(size_t p) const {
    import std.uri : encodeComponent;

    return "%s?page=%s&category=%s&from=%s&to=%s".format(path, p, encodeComponent(category),
      encodeComponent(from), encodeComponent(to));
  }
}

Cell severityCell(AuditSeverity s) {
  final switch (s) {
    static foreach (m; EnumMembers!AuditSeverity) {
  case m:
      return Cell(m.to!string, m.to!string == "info" ? "blue" : m.to!string == "warning" ? "yellow" : "red");
    }
  }
}

Cell outcomeCell(AuditOutcome o) {
  return Cell(o.to!string, o == AuditOutcome.success ? "green" : "red");
}

/// "2027-01-31 12:00:00" in UTC.
string shortTime(long stdTime) {
  auto text = timeToText(stdTime);
  return text.length >= 19 ? text[0 .. 10] ~ " " ~ text[11 .. 19] : text;
}

/// Renders a template to text. Pass the template's variables as aliases.
string fragment(string file, ALIASES...)() @trusted {
  import diet.html : compileHTMLDietFile;

  auto text = appender!string;
  compileHTMLDietFile!(file, ALIASES)(text);
  return text.data;
}

bool isFragmentRequest(HTTPServerRequest req) {
  return req.headers.get("HX-Request", "") == "true" && req.headers.get("HX-Boosted", "") != "true";
}

/// Sends the whole page, or to htmx only the content it swaps in together with the message.
void show(HTTPServerRequest req, HTTPServerResponse res, View view, string content) {
  if (isFragmentRequest(req)) {
    immutable oob = true;
    res.writeBody(content ~ fragment!("messages.dt", view, oob), "text/html; charset=utf-8");
  } else
    res.writeBody(fragment!("layout.dt", view, content), "text/html; charset=utf-8");
}
