/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Authorization of one use case call: resolves the caller's effective
/// permission on repositories, folders and documents and loads aggregates
/// with "not found" semantics for resources the caller may not read.
module neko.services.documents.application.services.access;

import std.uni : sicmp;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services.stores;

@safe:

/// Per-call authorization context. Grants and the folder tree of the tenant
/// are loaded lazily, at most once per call.
final class AccessContext {
  TenantId tenant;
  UserId user;
  string userName;
  PermissionLevel baseline;
  private Stores s;
  private PermissionLevel[string] grants;
  private bool grantsLoaded;
  private Folder[string] folderIndex;
  private bool foldersLoaded;

  this(const Principal principal, Stores stores) {
    if (!principal.isAuthenticated)
      throw new AuthenticationException();
    tenant = principal.tenantId;
    user = principal.userId;
    userName = principal.userName.length > 0 ? principal.userName : principal.userId.value;
    baseline = AccessPolicy.baseline(principal.scopes);
    s = stores;
  }

  // ── effective levels ────────────────────────────────────────────────────

  PermissionLevel ofRepository(const Repository r) {
    return resolvePermission(baseline, [AccessNode(ResourceType.repository, r.id.value, r.createdBy == user)], &grantOf);
  }

  PermissionLevel ofFolder(const Folder f) {
    return resolvePermission(baseline, folderChain(f), &grantOf);
  }

  PermissionLevel ofDocument(const Document d) {
    AccessNode[] chain = [AccessNode(ResourceType.document, d.id.value, d.createdBy == user)];
    if (!d.folderId.isEmpty) {
      Folder f;
      if (tryFolder(d.folderId.value, f))
        chain ~= folderChain(f);
      else
        chain ~= AccessNode(ResourceType.repository, d.repositoryId.value);
    } else
      chain ~= AccessNode(ResourceType.repository, d.repositoryId.value);
    return resolvePermission(baseline, chain, &grantOf);
  }

  /// Level on the container `folderId` ("" = repository root) of `repository`.
  PermissionLevel ofContainer(const Repository repository, string folderId) {
    if (folderId.length == 0)
      return ofRepository(repository);
    return ofFolder(folder(folderId));
  }

  // ── loading with authorization ──────────────────────────────────────────

  /// Repository readable by the caller (404 otherwise).
  Repository repository(string id) {
    Repository r;
    if (id.length == 0 || !s.repositories.tryFind(tenant, id, r) || !satisfies(ofRepository(r), PermissionLevel.read))
      throw new NotFoundException("Repository", id);
    return r;
  }

  Folder folder(string id) {
    Folder f;
    if (!tryFolder(id, f) || !satisfies(ofFolder(f), PermissionLevel.read))
      throw new NotFoundException("Folder", id);
    return f;
  }

  Document document(string id) {
    Document d;
    if (id.length == 0 || !s.documents.tryFind(tenant, id, d) || !satisfies(ofDocument(d), PermissionLevel.read))
      throw new NotFoundException("Document", id);
    return d;
  }

  /// Throw AccessDeniedException unless `actual` satisfies `required`.
  static void demand(PermissionLevel actual, PermissionLevel required, string action) {
    if (!satisfies(actual, required))
      throw new AccessDeniedException("Permission '" ~ cast(string) required ~ "' is required to " ~ action);
  }

  /// Writes need an active repository.
  static void demandWritable(const Repository r) {
    if (!r.isWritable)
      throw new ConflictException("Repository '" ~ r.name ~ "' is " ~ cast(string) r.status ~ " (read only)");
  }

  // ── folder tree helpers ─────────────────────────────────────────────────

  bool tryFolder(string id, out Folder f) {
    loadFolders();
    if (auto p = id in folderIndex) {
      f = *p;
      return true;
    }
    return false;
  }

  /// Path of a folder ("" for the root / unknown).
  string folderPath(FolderId id) {
    Folder f;
    return !id.isEmpty && tryFolder(id.value, f) ? f.path : "";
  }

  /// Folder ids from `f` up to its root folder.
  FolderId[] ancestorsOf(const Folder f) {
    FolderId[] ids;
    Folder cur = f;
    size_t guard;
    while (!cur.parentFolderId.isEmpty && guard++ < 1_000) {
      ids ~= cur.parentFolderId;
      if (!tryFolder(cur.parentFolderId.value, cur))
        break;
    }
    return ids;
  }

  /// Root → parent breadcrumbs of a folder.
  Folder[] breadcrumbsOf(const Folder f) {
    Folder[] list;
    foreach_reverse (id; ancestorsOf(f)) {
      Folder a;
      if (tryFolder(id.value, a))
        list ~= a;
    }
    return list;
  }

  /// Forget cached folders after a change made in this call.
  void invalidateFolders() {
    foldersLoaded = false;
    folderIndex = null;
  }

  private AccessNode[] folderChain(const Folder f) {
    AccessNode[] chain = [AccessNode(ResourceType.folder, f.id.value, f.createdBy == user)];
    Folder cur = f;
    size_t guard;
    while (!cur.parentFolderId.isEmpty && guard++ < 1_000) {
      if (!tryFolder(cur.parentFolderId.value, cur))
        break;
      chain ~= AccessNode(ResourceType.folder, cur.id.value, cur.createdBy == user);
    }
    chain ~= AccessNode(ResourceType.repository, f.repositoryId.value, false);
    return chain;
  }

  private void loadFolders() {
    if (foldersLoaded)
      return;
    foreach (f; s.folders.findAll(tenant))
      folderIndex[f.id.value] = f;
    foldersLoaded = true;
  }

  private PermissionLevel grantOf(ResourceType type, string id) {
    if (!grantsLoaded) {
      auto now = nowMillis();
      void add(string key, PermissionLevel level) {
        auto existing = key in grants;
        grants[key] = existing ? maxLevel(*existing, level) : level;
      }

      foreach (p; s.permissions.findAll(tenant))
        if (sicmp(p.userName, userName) == 0)
          add(cast(string) p.resourceType ~ ":" ~ p.resourceId, p.level);
      foreach (sh; s.shares.findAll(tenant))
        if (sh.shareType == ShareType.internal && sh.isUsable(now) && sicmp(sh.sharedWith, userName) == 0)
          add("document:" ~ sh.documentId.value, sh.permissionLevel);
      grantsLoaded = true;
    }
    if (auto level = (cast(string) type ~ ":" ~ id) in grants)
      return *level;
    return PermissionLevel.none;
  }
}

/// Creates access contexts.
class AccessService {
  private Stores s;

  this(Stores stores) {
    s = stores;
  }

  AccessContext context(const Principal principal) {
    return new AccessContext(principal, s);
  }
}
