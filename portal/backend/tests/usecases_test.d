/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Use-case tests against the in-memory adapters: rights, privilege escalation, last-admin guard, file storage.
module usecases_test;

import std.algorithm : canFind, map;
import std.array : array;
import uim.platform.portal;

private Container fixture() {
  AppConfig c;
  c.storage = "memory";
  c.maxUploadMB = 1;
  auto k = buildContainer(c, 1000);
  bootstrapPortal(k.repos, k.hasher, "admin", "admin-pass-1");
  return k;
}

private bool throws(E : Throwable = PortalException)(scope void delegate() dg) {
  try
    dg();
  catch (E)
    return true;
  return false;
}

unittest {
  auto k = fixture();
  auto admin = k.auth.login("admin", "admin-pass-1");
  assert(admin.can(Right.rolesWrite) && admin.rights.length == allRights.length);
  assert(throws!UnauthorizedException({ k.auth.login("admin", "wrong"); }));
  assert(throws!UnauthorizedException({ k.auth.login("nobody", "admin-pass-1"); }));

  // Viewer can read but not write sites
  auto viewerUser = k.users.create(admin, UserInput("vera", "Vera", "vera@example.com", "viewer-pass-1", [viewerRoleId], "de"));
  auto vera = k.auth.login("vera", "viewer-pass-1");
  assert(vera.locale == "de" && vera.roleNames == ["Viewer"]);
  auto site = k.sites.create(admin, SiteInput("Intranet", "intranet", "", "en"));
  assert(k.sites.list(vera).length == 1);
  assert(throws!ForbiddenException({ k.sites.create(vera, SiteInput("X", "x-site")); }));
  assert(throws!ConflictException({ k.sites.create(admin, SiteInput("Dup", "intranet")); }));
  assert(throws!ValidationException({ k.sites.create(admin, SiteInput("Bad", "Bad Slug")); }));
  assert(k.sites.publish(admin, site.id).publishedVersion == 1);
  assert(k.sites.unpublish(admin, site.id).status == SiteStatus.draft);

  // Rights changes take effect on the next principal lookup
  auto viewerRole = k.roles.get(admin, viewerRoleId);
  k.roles.update(admin, viewerRoleId, RoleInput(viewerRole.name, viewerRole.description, viewerRole.rights ~ Right.sitesWrite));
  assert(k.auth.principalOf(viewerUser.id).can(Right.sitesWrite));

  // An editor cannot grant rights they lack, nor assign the administrator role
  auto ed = k.users.create(admin, UserInput("eddie", "Eddie", "", "editor-pass-1", [editorRoleId, viewerRoleId]));
  auto eddie = k.auth.principalOf(ed.id);
  assert(!eddie.can(Right.rolesWrite));
  auto r2 = k.roles.create(admin, RoleInput("Managers", "", [Right.usersRead, Right.usersWrite]));
  auto managerUser = k.users.create(admin, UserInput("mia", "Mia", "", "manager-pass-1", [r2.id]));
  auto mia = k.auth.principalOf(managerUser.id);
  assert(throws!ForbiddenException({ k.users.update(mia, ed.id, UserInput("eddie", "Eddie", "", "", [administratorRoleId])); }));
  assert(throws!ForbiddenException({ k.roles.create(mia, RoleInput("Escalate", "", [Right.rolesWrite])); }));

  // Last administrator is protected; system role stays complete; roles in use cannot be deleted
  auto adminUser = k.repos.users.all.filterUser("admin");
  assert(throws!ValidationException({ k.users.update(admin, adminUser.id, UserInput("admin", "A", "", "", [viewerRoleId])); }));
  assert(throws!ValidationException({ k.users.remove(admin, adminUser.id); }));
  assert(k.roles.update(admin, administratorRoleId, RoleInput("Administrator", "", [])).rights.length == allRights.length);
  assert(throws!ValidationException({ k.roles.remove(admin, administratorRoleId); }));
  assert(throws!ValidationException({ k.roles.remove(admin, editorRoleId); }));

  // Profile: language and password change
  auto p = k.users.updateProfile(vera, ProfileInput("Vera V.", "", "en", "viewer-pass-1", "viewer-pass-2"));
  assert(p.locale == "en");
  assert(k.auth.login("vera", "viewer-pass-2").displayName == "Vera V.");
  assert(throws!ValidationException({ k.users.updateProfile(vera, ProfileInput("V", "", "en", "wrong", "whatever-123")); }));
}

unittest {
  auto k = fixture();
  auto admin = k.auth.login("admin", "admin-pass-1");
  auto f = k.files.upload(admin, FileUpload("../secret/report.pdf", "docs/2026", "application/pdf; charset=x", cast(const(ubyte)[]) "hello"));
  assert(f.name == "report.pdf" && f.folder == "docs/2026" && f.contentType == "application/pdf" && f.size == 5);
  assert(f.sha256 == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824");
  ubyte[] content;
  assert(k.files.download(admin, f.id, content).name == "report.pdf" && content == cast(const(ubyte)[]) "hello");
  assert(k.files.list(admin, "docs").length == 1 && k.files.list(admin, "images").length == 0);
  assert(k.files.stats(admin).bytes == 5);
  assert(throws!ValidationException({ k.files.upload(admin, FileUpload("big.bin", "", "", new ubyte[2 * 1024 * 1024])); }));
  assert(throws!ValidationException({ k.files.upload(admin, FileUpload("x.txt", "../etc", "", [1])); }));

  auto viewer = k.users.create(admin, UserInput("vic", "Vic", "", "viewer-pass-1", [viewerRoleId]));
  auto vic = k.auth.principalOf(viewer.id);
  assert(throws!ForbiddenException({ k.files.upload(vic, FileUpload("a.txt", "", "", [1])); }));
  assert(throws!ForbiddenException({ k.files.remove(vic, f.id); }));
  k.files.remove(admin, f.id);
  assert(!k.blobs.exists(f.id.value) && k.files.list(admin).length == 0);
}

private User filterUser(User[] users, string name) {
  foreach (u; users)
    if (u.username == name)
      return u;
  assert(0, name);
}
