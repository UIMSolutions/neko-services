/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Rights (permissions) a role can grant. Every right is `<resource>.<action>`.
module uim.platform.portal.domain.enumerations.rights;

@safe:

enum Right : string {
  dashboardView = "dashboard.view",
  sitesRead = "sites.read",
  sitesWrite = "sites.write",
  sitesPublish = "sites.publish",
  sitesDelete = "sites.delete",
  filesRead = "files.read",
  filesWrite = "files.write",
  filesDelete = "files.delete",
  rolesRead = "roles.read",
  rolesWrite = "roles.write",
  usersRead = "users.read",
  usersWrite = "users.write",
}

/// Every right, in declaration order.
immutable Right[] allRights = [__traits(allMembers, Right)].length ? () {
  Right[] r;
  static foreach (m; __traits(allMembers, Right))
    r ~= __traits(getMember, Right, m);
  return r;
}() : null;

/// The resource part ("sites" for "sites.write").
string resourceOf(Right r) pure {
  import std.string : indexOf;

  auto s = cast(string) r;
  auto i = s.indexOf('.');
  return i < 0 ? s : s[0 .. i];
}

/// The action part ("write" for "sites.write").
string actionOf(Right r) pure {
  import std.string : indexOf;

  auto s = cast(string) r;
  auto i = s.indexOf('.');
  return i < 0 ? "" : s[i + 1 .. $];
}

/// Parse "sites.write"; false if unknown.
bool tryParseRight(string s, out Right r) pure {
  foreach (x; allRights)
    if (cast(string) x == s) {
      r = x;
      return true;
    }
  return false;
}

/// The distinct resources in display order.
string[] rightResources() pure {
  import std.algorithm : canFind;

  string[] result;
  foreach (r; allRights)
    if (!result.canFind(r.resourceOf))
      result ~= r.resourceOf;
  return result;
}

///
unittest {
  assert(allRights.length == 12);
  assert(Right.sitesWrite.resourceOf == "sites" && Right.sitesWrite.actionOf == "write");
  Right r;
  assert(tryParseRight("files.delete", r) && r == Right.filesDelete);
  assert(!tryParseRight("nope", r));
  assert(rightResources == ["dashboard", "sites", "files", "roles", "users"]);
}
