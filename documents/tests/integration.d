/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// End-to-end tests of the wired use cases (in-memory storage).
module integration;

import std.algorithm : canFind, map;
import std.array : array;
import neko.services.documents;

private DocumentsConfig testConfig() {
  DocumentsConfig cfg;
  cfg.storage = "memory";
  cfg.passwordIterations = 1_000;
  cfg.adminPassword = "admin-pass-1";
  cfg.jwtSecret = "integration-test-secret-0123456789abcdef";
  return cfg;
}

private bool throws(E)(scope void delegate() action) {
  try
    action();
  catch (E)
    return true;
  return false;
}

private const(ubyte)[] bytes(string s) {
  return cast(const(ubyte)[]) s;
}

private struct World {
  Container container;
  UseCases uc;
  Principal admin;
  Principal editor;
  Principal editor2;
  Principal viewer;
  string repoId;
}

private Principal signIn(UseCases uc, string user, string password) {
  auto tokens = uc.authentication.login(LoginRequest("", user, password));
  return uc.authentication.authenticate(tokens.accessToken);
}

private World newWorld(Overrides o = Overrides.init) {
  World w;
  w.container = new Container(testConfig(), o);
  w.uc = w.container.useCases;
  w.admin = signIn(w.uc, "admin", "admin-pass-1");
  foreach (u; [["editor", "editor"], ["editor2", "editor"], ["viewer", "viewer"]]) {
    CreateUserRequest r;
    r.userName = u[0];
    r.password = u[0] ~ "-pass-1";
    r.roles = [u[1]];
    w.uc.users.create(w.admin, r);
  }
  w.editor = signIn(w.uc, "editor", "editor-pass-1");
  w.editor2 = signIn(w.uc, "editor2", "editor2-pass-1");
  w.viewer = signIn(w.uc, "viewer", "viewer-pass-1");
  w.repoId = w.uc.repositories.list(w.admin)[0].id;
  return w;
}

private UploadRequest upload(string repo, string folder, string fileName, string content) {
  UploadRequest r;
  r.repositoryId = repo;
  r.folderId = folder;
  r.fileName = fileName;
  r.data = bytes(content);
  return r;
}

private UploadRequest newVersion(string documentId, string content, bool major = false) {
  UploadRequest r;
  r.documentId = documentId;
  r.data = bytes(content);
  r.majorVersion = major;
  return r;
}

private FolderView folder(UseCases uc, const Principal p, string repo, string parent, string name) {
  FolderInput f;
  f.repositoryId = repo;
  f.parentFolderId = parent;
  f.name = name;
  return uc.folders.create(p, f);
}

// ── authentication & bootstrap ─────────────────────────────────────────────
unittest {
  auto w = newWorld();
  assert(w.container.bootstrap.adminCreated && w.container.bootstrap.repositoryCreated);
  assert(w.uc.repositories.list(w.admin)[0].name == "Documents");
  assert(throws!AuthenticationException(() { w.uc.authentication.login(LoginRequest("", "admin", "wrong")); }));
  assert(throws!AuthenticationException(() { w.uc.authentication.authenticate("garbage"); }));
  assert(w.admin.can(Scope.admin) && w.editor.can(Scope.write) && !w.viewer.can(Scope.write));

  // refresh rotation + reuse detection
  auto t1 = w.uc.authentication.login(LoginRequest("", "editor", "editor-pass-1"));
  auto t2 = w.uc.authentication.refresh(RefreshRequest(t1.refreshToken));
  assert(t2.refreshToken != t1.refreshToken);
  assert(throws!AuthenticationException(() { w.uc.authentication.refresh(RefreshRequest(t1.refreshToken)); }));
  assert(throws!AuthenticationException(() { w.uc.authentication.refresh(RefreshRequest(t2.refreshToken)); }),
      "reuse of a rotated token revokes the whole family");

  // anonymous principals are rejected by every use case
  assert(throws!AuthenticationException(() { w.uc.repositories.list(Principal.init); }));
}

// ── repositories & folders ─────────────────────────────────────────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  RepositoryInput ri;
  ri.name = "Contracts";
  ri.allowedFileTypes = [".PDF", "txt"];
  ri.maxFileSize = 10;
  assert(throws!AccessDeniedException(() { uc.repositories.create(w.editor, ri); }));
  auto repo = uc.repositories.create(w.admin, ri);
  assert(repo.allowedFileTypes == ["pdf", "txt"] && repo.myPermission == "owner");
  assert(throws!ConflictException(() { uc.repositories.create(w.admin, ri); }), "repository names are unique");

  auto a = folder(uc, w.editor, repo.id, "", "A");
  auto b = folder(uc, w.editor, repo.id, a.id, "B");
  auto c = folder(uc, w.editor, repo.id, b.id, "C");
  assert(c.path == "/A/B/C");
  assert(throws!ConflictException(() { folder(uc, w.editor, repo.id, a.id, "b"); }), "names unique ignoring case");
  assert(throws!AccessDeniedException(() { folder(uc, w.viewer, repo.id, "", "X"); }));
  assert(throws!ValidationException(() { folder(uc, w.editor, repo.id, "", "a/b"); }));

  // rename → descendants follow
  FolderInput rename;
  rename.name = "Alpha";
  uc.folders.update(w.editor, a.id, rename);
  assert(uc.folders.get(w.editor, c.id).path == "/Alpha/B/C");

  // move: cycles are rejected, paths follow
  assert(throws!ConflictException(() { uc.folders.move(w.editor, a.id, c.id); }));
  assert(throws!ConflictException(() { uc.folders.move(w.editor, a.id, a.id); }));
  uc.folders.move(w.editor, c.id, "");
  assert(uc.folders.get(w.editor, c.id).path == "/C");

  // browse with breadcrumbs
  auto view = uc.folders.browse(w.viewer, repo.id, b.id);
  assert(view.breadcrumbs.length == 1 && view.breadcrumbs[0].name == "Alpha" && view.folder.name == "B");
  assert(uc.folders.browse(w.viewer, repo.id, "").folders.map!(f => f.name).array == ["Alpha", "C"]);

  // repository policy: extension and size
  assert(throws!ValidationException(() { uc.versions.upload(w.editor, upload(repo.id, "", "x.exe", "abc")); }));
  assert(throws!ValidationException(() { uc.versions.upload(w.editor, upload(repo.id, "", "x.txt", "more than ten bytes")); }));
  uc.versions.upload(w.editor, upload(repo.id, b.id, "ok.txt", "small"));

  // non-empty folder / repository need recursive / force
  assert(throws!ConflictException(() { uc.folders.remove(w.admin, a.id, false); }));
  uc.folders.remove(w.admin, a.id, true);
  assert(throws!NotFoundException(() { uc.folders.get(w.admin, b.id); }));
  assert(uc.documents.search(w.admin, DocumentQuery(repo.id)).total == 0);
  assert(throws!ConflictException(() { uc.repositories.remove(w.admin, repo.id, false); }), "folder C remains");
  assert(throws!AccessDeniedException(() { uc.repositories.remove(w.editor, repo.id, true); }));
  uc.repositories.remove(w.admin, repo.id, true);
  assert(uc.repositories.list(w.admin).length == 1);

  // read-only repositories
  uc.repositories.setStatus(w.admin, w.repoId, RepositoryStatus.archived);
  assert(throws!ConflictException(() { folder(uc, w.admin, w.repoId, "", "Z"); }));
  uc.repositories.setStatus(w.admin, w.repoId, RepositoryStatus.active);
}

// ── versioning, check-out / check-in, download, restore ────────────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  auto doc = uc.versions.upload(w.editor, upload(w.repoId, "", "Report.txt", "v1"));
  assert(doc.versionLabel == "1.0" && doc.status == "active" && doc.versionCount == 1 && doc.mimeType == "text/plain");
  assert(doc.myPermission == "owner", "creator owns the document");
  assert(throws!ConflictException(() { uc.versions.upload(w.editor, upload(w.repoId, "", "report.TXT", "x")); }));

  // identical content creates no version; minor / major numbering
  assert(uc.versions.upload(w.editor, newVersion(doc.id, "v1")).versionLabel == "1.0");
  assert(uc.versions.upload(w.editor, newVersion(doc.id, "v2")).versionLabel == "1.1");
  assert(uc.versions.upload(w.editor2, newVersion(doc.id, "v3", true)).versionLabel == "2.0");
  auto versions = uc.versions.list(w.viewer, doc.id);
  assert(versions.map!(v => v.label).array == ["2.0", "1.1", "1.0"]);
  assert(versions[0].status == "current" && versions[1].status == "superseded");
  assert(cast(string) uc.versions.download(w.viewer, doc.id, "").data == "v3");
  assert(cast(string) uc.versions.download(w.viewer, doc.id, versions[2].id).data == "v1");

  // viewers read but never write
  assert(throws!AccessDeniedException(() { uc.versions.upload(w.viewer, newVersion(doc.id, "nope")); }));
  assert(throws!AccessDeniedException(() { uc.versions.checkOut(w.viewer, doc.id); }));

  // check-out locks the document for everybody else
  auto locked = uc.versions.checkOut(w.editor, doc.id);
  assert(locked.status == "checkedOut" && locked.checkedOutByMe && locked.checkedOutByName == "editor");
  assert(throws!ConflictException(() { uc.versions.checkOut(w.editor2, doc.id); }));
  assert(throws!ConflictException(() { uc.versions.upload(w.editor2, newVersion(doc.id, "other")); }));
  DocumentInput change;
  change.name = "Renamed.txt";
  assert(throws!ConflictException(() { uc.documents.update(w.editor2, doc.id, change); }));
  assert(throws!ConflictException(() { uc.versions.checkIn(w.editor2, newVersion(doc.id, "")); }));
  assert(throws!AccessDeniedException(() { uc.versions.cancelCheckOut(w.editor2, doc.id); }));

  auto checkedIn = uc.versions.checkIn(w.editor, newVersion(doc.id, "v4"));
  assert(checkedIn.status == "active" && !checkedIn.checkedOutByMe && checkedIn.versionLabel == "2.1");
  uc.versions.checkOut(w.editor, doc.id);
  assert(uc.versions.cancelCheckOut(w.admin, doc.id).status == "active", "admins may break a lock");

  // restore creates a new version with the old content
  auto restored = uc.versions.restore(w.editor, doc.id, versions[2].id, "");
  assert(restored.versionLabel == "2.2" && cast(string) uc.versions.download(w.editor, doc.id, "").data == "v1");
  assert(uc.versions.list(w.editor, doc.id)[0].comment == "Restored from version 1.0");

  // archive makes it read only and hides it from listings
  uc.documents.archive(w.editor, doc.id);
  assert(throws!ConflictException(() { uc.versions.upload(w.editor, newVersion(doc.id, "v5")); }));
  assert(uc.documents.search(w.editor, DocumentQuery(w.repoId)).total == 0);
  DocumentQuery archived;
  archived.status = "archived";
  assert(uc.documents.search(w.editor, archived).total == 1);
  uc.documents.unarchive(w.editor, doc.id);

  // delete removes versions and content
  assert(throws!AccessDeniedException(() { uc.documents.remove(w.editor2, doc.id); }));
  uc.documents.remove(w.editor, doc.id);
  assert(uc.versions.listAll(w.admin).length == 0);
}

// ── permissions: inherited grants elevate viewers, ownership ───────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  auto projects = folder(uc, w.editor, w.repoId, "", "Projects");
  auto sub = folder(uc, w.editor, w.repoId, projects.id, "2026");
  assert(throws!AccessDeniedException(() { uc.versions.upload(w.viewer, upload(w.repoId, sub.id, "a.txt", "a")); }));

  PermissionInput grant;
  grant.resourceType = ResourceType.folder;
  grant.resourceId = projects.id;
  grant.userName = "viewer";
  grant.level = PermissionLevel.write;
  assert(throws!AccessDeniedException(() { uc.permissions.grant(w.viewer, grant); }));
  auto granted = uc.permissions.grant(w.editor, grant); // creator of the folder = owner
  assert(granted.level == "write" && granted.resourceName == "/Projects");
  assert(uc.permissions.grant(w.editor, grant).id == granted.id, "grant is an upsert");

  auto doc = uc.versions.upload(w.viewer, upload(w.repoId, sub.id, "a.txt", "a"));
  assert(doc.versionLabel == "1.0", "write inherited from the parent folder");
  assert(uc.permissions.effective(w.viewer, "folder", sub.id).canWrite);
  assert(!uc.permissions.effective(w.viewer, "repository", w.repoId).canWrite);

  // nobody grants more than he has
  grant.level = PermissionLevel.owner;
  grant.userName = "editor2";
  grant.resourceType = ResourceType.document;
  grant.resourceId = doc.id;
  assert(throws!AccessDeniedException(() { uc.permissions.grant(w.editor2, grant); }));

  uc.permissions.revoke(w.editor, granted.id);
  assert(throws!AccessDeniedException(() { uc.versions.upload(w.viewer, upload(w.repoId, sub.id, "b.txt", "b")); }));
  assert(uc.permissions.list(w.editor, "folder", projects.id).length == 0);
}

// ── shares ─────────────────────────────────────────────────────────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  auto doc = uc.versions.upload(w.editor, upload(w.repoId, "", "Offer.pdf", "%PDF-1.7"));

  // public link: read only, token returned once, revocable
  ShareInput link;
  link.documentId = doc.id;
  link.shareType = ShareType.public_;
  assert(throws!AccessDeniedException(() { uc.shares.create(w.viewer, link); }));
  link.permissionLevel = PermissionLevel.write;
  assert(throws!ValidationException(() { uc.shares.create(w.editor, link); }));
  link.permissionLevel = PermissionLevel.read;
  link.expiresAt = nowMillis() + 400L * millisPerDay;
  assert(throws!ValidationException(() { uc.shares.create(w.editor, link); }), "link lifetime is capped");
  link.expiresAt = 0;
  auto created = uc.shares.create(w.editor, link);
  assert(created.token.length >= 40 && created.share.expiresAt > nowMillis());
  assert(uc.shares.resolve(created.token).documentName == "Offer.pdf");
  assert(cast(string) uc.shares.downloadShared(created.token).data == "%PDF-1.7");
  assert(uc.shares.list(w.editor, doc.id)[0].accessCount == 1);
  assert(throws!NotFoundException(() { uc.shares.resolve(created.token ~ "x"); }));
  uc.shares.revoke(w.editor, created.share.id);
  assert(throws!NotFoundException(() { uc.shares.downloadShared(created.token); }));

  // internal share acts as a grant
  DocumentInput change;
  change.name = "Offer v2.pdf";
  assert(throws!AccessDeniedException(() { uc.documents.update(w.viewer, doc.id, change); }));
  ShareInput internal;
  internal.documentId = doc.id;
  internal.sharedWith = "viewer";
  internal.permissionLevel = PermissionLevel.write;
  uc.shares.create(w.editor, internal);
  assert(throws!ConflictException(() { uc.shares.create(w.editor, internal); }));
  assert(uc.documents.update(w.viewer, doc.id, change).name == "Offer v2.pdf");
  assert(uc.shares.list(w.viewer, "").length == 1, "shares with me are listed");

  // expiry via maintenance
  auto expiring = uc.shares.create(w.editor, link);
  Share stored;
  assert(w.container.stores.shares.tryFind(TenantId("default"), expiring.share.id, stored));
  stored.expiresAt = nowMillis() - 1;
  w.container.stores.shares.save(stored);
  assert(uc.maintenance.run().sharesExpired == 1);
  assert(throws!NotFoundException(() { uc.shares.resolve(expiring.token); }));
}

// ── favorites, search, dashboard, cascades ─────────────────────────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  auto f = folder(uc, w.editor, w.repoId, "", "Invoices");
  auto d1 = uc.versions.upload(w.editor, upload(w.repoId, f.id, "January.txt", "1"));
  auto d2 = uc.versions.upload(w.editor, upload(w.repoId, f.id, "February.txt", "22"));
  DocumentInput tags;
  tags.name = "February.txt";
  tags.tags = ["finance", " finance ", "q1"];
  tags.properties = ["customer": "ACME"];
  auto tagged = uc.documents.update(w.editor, d2.id, tags);
  assert(tagged.tags == ["finance", "q1"] && tagged.properties["customer"] == "ACME");

  DocumentQuery q;
  q.text = "jan";
  assert(uc.documents.search(w.viewer, q).items.map!(d => d.name).array == ["January.txt"]);
  q = DocumentQuery.init;
  q.tag = "FINANCE";
  assert(uc.documents.search(w.viewer, q).total == 1);
  q = DocumentQuery.init;
  q.orderBy = "-fileSize";
  assert(uc.documents.search(w.viewer, q).items[0].name == "February.txt");

  auto fav = uc.favorites.add(w.viewer, "document", d1.id);
  assert(uc.favorites.add(w.viewer, "document", d1.id).id == fav.id, "idempotent");
  assert(fav.path == "/Invoices/January.txt");
  assert(uc.documents.get(w.viewer, d1.id).isFavorite && !uc.documents.get(w.editor, d1.id).isFavorite);
  assert(throws!NotFoundException(() { uc.favorites.remove(w.editor, fav.id); }), "favorites are personal");

  uc.versions.checkOut(w.editor, d2.id);
  auto dash = uc.dashboard.summary(w.editor);
  assert(dash.documents == 2 && dash.folders == 1 && dash.repositories == 1 && dash.versions == 2);
  assert(dash.storageBytes == 3 && dash.checkedOut == 1 && dash.checkedOutByMe == 1);

  // moving a document between repositories respects the target policy
  RepositoryInput ri;
  ri.name = "PDF only";
  ri.allowedFileTypes = ["pdf"];
  auto pdf = uc.repositories.create(w.admin, ri);
  assert(throws!ValidationException(() { uc.documents.move(w.editor, d1.id, pdf.id, ""); }));
  assert(uc.documents.move(w.editor, d1.id, "", "").path == "/January.txt");

  uc.documents.remove(w.editor, d1.id);
  assert(uc.favorites.list(w.viewer).length == 0, "favorites of deleted documents disappear");
}

// ── recursive delete respects locks of other users ─────────────────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  auto f = folder(uc, w.editor, w.repoId, "", "Locked");
  auto d = uc.versions.upload(w.editor, upload(w.repoId, f.id, "busy.txt", "x"));
  uc.versions.checkOut(w.editor, d.id);
  assert(throws!ConflictException(() { uc.folders.remove(w.admin, f.id, true); }));
  uc.versions.checkIn(w.editor, newVersion(d.id, ""));
  uc.folders.remove(w.admin, f.id, true);
  assert(throws!NotFoundException(() { uc.documents.get(w.admin, d.id); }));
}

// ── tenant isolation ───────────────────────────────────────────────────────
unittest {
  auto w = newWorld();
  auto uc = w.uc;
  auto doc = uc.versions.upload(w.editor, upload(w.repoId, "", "secret.txt", "s"));
  Principal other = w.admin;
  other.tenantId = TenantId("other");
  assert(uc.repositories.list(other).length == 0);
  assert(throws!NotFoundException(() { uc.documents.get(other, doc.id); }));
  assert(throws!NotFoundException(() { uc.versions.download(other, doc.id, ""); }));
  assert(uc.documents.search(other, DocumentQuery.init).total == 0);
}

// ── persistence: snapshots survive a restart ───────────────────────────────
unittest {
  Overrides o;
  o.storage = new MemorySnapshotStorage;
  o.content = new MemoryContentStore;
  auto w = newWorld(o);
  auto doc = w.uc.versions.upload(w.editor, upload(w.repoId, "", "keep.txt", "persisted"));
  w.container.snapshots.flush();

  auto restarted = new Container(testConfig(), o);
  assert(!restarted.bootstrap.adminCreated, "users were restored");
  auto editor = signIn(restarted.useCases, "editor", "editor-pass-1");
  auto back = restarted.useCases.documents.get(editor, doc.id);
  assert(back.name == "keep.txt" && back.versionLabel == "1.0");
  assert(cast(string) restarted.useCases.versions.download(editor, doc.id, "").data == "persisted");
}
