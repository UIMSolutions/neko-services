/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The model every Diet template receives as `page`.
module uim.platform.portal.presentation.web.page;

import uim.platform.portal.domain;
import uim.platform.portal.application.dtos;
import uim.platform.portal.presentation.web.i18n;
import uim.platform.portal.presentation.web.format;

@safe:

struct NavItem {
  string key; // active marker and translation "nav.<key>"
  string href;
  string icon;
}

struct Page {
  // ── Shell
  string serviceName;
  string title;
  /// Which navigation entry is active (also selects "help.<active>").
  string active;
  Translator tr;
  Principal user;
  string csrf;
  string ok;
  string err;
  /// Current path, for the language switch ("/lang/de?next=<path>").
  string path;
  NavItem[] mainNav;
  NavItem[] adminNav;
  StoredFile[] recentFiles;
  FileStorageStats storage;

  // ── Content
  bool isNew;
  Site[] sites;
  Site site;
  Role[] roles;
  Role role;
  size_t[string] roleUserCounts;
  User[] users;
  User editUser;
  StoredFile[] files;
  string[] folders;
  string folder;
  size_t siteCount, publishedCount, userCount, roleCount;
  string next;
  string username;
  int status;
  string message;

  string t(string key) const {
    return tr.t(key);
  }

  string tf(Args...)(string key, Args args) const {
    return tr.tf(key, args);
  }

  bool can(Right r) const {
    return user.can(r);
  }

  /// The current path, URL-encoded (for "?next=").
  string here() const @trusted {
    import std.uri : encodeComponent;

    return encodeComponent(path.length ? path : "/");
  }

  /// Up to two initials for the avatar ("Jane Doe" → "JD").
  string initials() const {
    import std.conv : to;
    import std.uni : toUpper;

    auto name = user.displayName.length ? user.displayName : user.username;
    dstring result;
    bool take = true;
    foreach (dchar ch; name) {
      if (ch == ' ' || ch == '.' || ch == '-' || ch == '_') {
        take = true;
        continue;
      }
      if (take && result.length < 2)
        result ~= ch.toUpper;
      take = false;
    }
    return result.to!string;
  }

  string lang() const {
    return tr.code;
  }

  string time(long stdTime) const {
    return formatDateTime(stdTime, tr.locale);
  }

  string bytes(ulong n) const {
    return formatBytes(n, tr.locale);
  }

  string icon(string contentType) const {
    return fileIcon(contentType);
  }

  string rightLabel(Right r) const {
    return tr.t("right." ~ cast(string) r);
  }

  /// Percentage (0–100) for progress bars.
  int percent(ulong part, ulong whole) const {
    return whole == 0 ? 0 : cast(int)(part * 100 / whole);
  }

  string roleName(RoleId id) const {
    foreach (r; roles)
      if (r.id == id)
        return r.name;
    return id.value;
  }

  bool hasRole(RoleId id) const {
    import std.algorithm : canFind;

    return editUser.roleIds.canFind(id);
  }

  /// Rights of `resource` in display order (rows of the rights matrix).
  Right[] rightsOf(string resource) const {
    Right[] result;
    foreach (r; allRights)
      if (r.resourceOf == resource)
        result ~= r;
    return result;
  }

  string[] resources() const {
    return rightResources();
  }
}
