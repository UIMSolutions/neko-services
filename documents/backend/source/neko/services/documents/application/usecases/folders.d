/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Folder hierarchy: create, rename, move (cycle safe, paths follow), delete, browse.
module neko.services.documents.application.usecases.folders;

import std.algorithm : canFind, startsWith;
import std.string : strip;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.application.usecases.support;
import neko.services.documents.ports;

@safe:

class FolderService : IFolderUseCase {
  private Stores s;
  private AccessService access;
  private CascadeService cascade;

  this(Stores stores, AccessService access, CascadeService cascade) {
    s = stores;
    this.access = access;
    this.cascade = cascade;
  }

  FolderView[] list(const Principal principal, string repositoryId, string parentFolderId, bool all) {
    auto ctx = access.context(principal);
    FolderView[] views;
    foreach (f; s.folders.findAll(ctx.tenant)) {
      if (repositoryId.length > 0 && f.repositoryId.value != repositoryId)
        continue;
      if (!all && f.parentFolderId.value != parentFolderId)
        continue;
      auto level = ctx.ofFolder(f);
      if (satisfies(level, PermissionLevel.read))
        views ~= FolderView.from(f, level);
    }
    if (all) {
      import std.algorithm : sort;

      views.sort!((a, b) => a.path < b.path);
      return views;
    }
    return sortedFolders(views);
  }

  FolderView get(const Principal principal, string id) {
    auto ctx = access.context(principal);
    auto f = ctx.folder(id);
    return FolderView.from(f, ctx.ofFolder(f));
  }

  FolderView create(const Principal principal, FolderInput input) {
    auto ctx = access.context(principal);
    Repository repo;
    if (!s.repositories.tryFind(ctx.tenant, input.repositoryId, repo))
      throw new ValidationException("Unknown repository '" ~ input.repositoryId ~ "'");
    AccessContext.demandWritable(repo);

    Folder parent;
    string parentPath;
    if (input.parentFolderId.length > 0) {
      parent = ctx.folder(input.parentFolderId);
      if (parent.repositoryId != repo.id)
        throw new ValidationException("Parent folder belongs to another repository");
      parentPath = parent.path;
    }
    AccessContext.demand(ctx.ofContainer(repo, input.parentFolderId), PermissionLevel.write, "create folders here");

    auto now = nowMillis();
    Folder f;
    f.id = FolderId(newId());
    f.tenantId = ctx.tenant;
    f.repositoryId = repo.id;
    f.parentFolderId = FolderId(input.parentFolderId);
    f.name = input.name.strip;
    f.description = input.description.strip;
    f.path = childPath(parentPath, f.name);
    f.createdBy = ctx.user;
    f.createdAt = now;
    f.updatedAt = now;
    ensureValid(f);
    ensureNameFree(s, ctx.tenant, repo.id, f.parentFolderId, f.name);
    s.folders.save(f);
    ctx.invalidateFolders();
    return FolderView.from(f, ctx.ofFolder(f));
  }

  FolderView update(const Principal principal, string id, FolderInput input) {
    auto ctx = access.context(principal);
    auto f = ctx.folder(id);
    AccessContext.demandWritable(repositoryOf(ctx, f));
    AccessContext.demand(ctx.ofFolder(f), PermissionLevel.write, "change the folder");

    auto newName = input.name.strip.length > 0 ? input.name.strip : f.name;
    f.description = input.description.strip;
    if (newName != f.name) {
      f.name = newName;
      ensureValid(f);
      ensureNameFree(s, ctx.tenant, f.repositoryId, f.parentFolderId, newName, f.id.value);
      relocate(ctx, f, childPath(parentPathOf(ctx, f.parentFolderId), newName));
    } else {
      ensureValid(f);
      f.updatedAt = nowMillis();
      s.folders.save(f);
    }
    ctx.invalidateFolders();
    return FolderView.from(f, ctx.ofFolder(f));
  }

  FolderView move(const Principal principal, string id, string newParentFolderId) {
    auto ctx = access.context(principal);
    auto f = ctx.folder(id);
    AccessContext.demandWritable(repositoryOf(ctx, f));
    AccessContext.demand(ctx.ofFolder(f), PermissionLevel.write, "move the folder");
    if (f.parentFolderId.value == newParentFolderId)
      return FolderView.from(f, ctx.ofFolder(f));

    string targetPath;
    if (newParentFolderId.length > 0) {
      auto target = ctx.folder(newParentFolderId);
      if (target.repositoryId != f.repositoryId)
        throw new ValidationException("Folders can only be moved within their repository");
      if (target.id == f.id || ctx.ancestorsOf(target).canFind(f.id))
        throw new ConflictException("A folder cannot be moved into itself or one of its sub folders");
      AccessContext.demand(ctx.ofFolder(target), PermissionLevel.write, "move folders into the target");
      targetPath = target.path;
    } else {
      auto repo = repositoryOf(ctx, f);
      AccessContext.demand(ctx.ofRepository(repo), PermissionLevel.write, "move folders to the repository root");
    }
    ensureNameFree(s, ctx.tenant, f.repositoryId, FolderId(newParentFolderId), f.name, f.id.value);
    f.parentFolderId = FolderId(newParentFolderId);
    relocate(ctx, f, childPath(targetPath, f.name));
    ctx.invalidateFolders();
    return FolderView.from(f, ctx.ofFolder(f));
  }

  void remove(const Principal principal, string id, bool recursive) {
    auto ctx = access.context(principal);
    auto f = ctx.folder(id);
    AccessContext.demandWritable(repositoryOf(ctx, f));
    AccessContext.demand(ctx.ofFolder(f), PermissionLevel.admin, "delete the folder");
    bool empty = true;
    foreach (child; s.folders.findAll(ctx.tenant))
      if (child.parentFolderId == f.id)
        empty = false;
    foreach (d; s.documents.findAll(ctx.tenant))
      if (d.folderId == f.id)
        empty = false;
    if (!empty && !recursive)
      throw new ConflictException("Folder is not empty (use recursive=true to delete its contents)");
    if (recursive)
      foreach (d; s.documents.findAll(ctx.tenant))
        if (d.isLockedFor(ctx.user) && isBelow(ctx, d.folderId, f.id))
          throw new ConflictException("Document '" ~ d.name ~ "' is checked out by " ~ d.checkedOutByName);
    cascade.removeFolderTree(f);
  }

  BrowseView browse(const Principal principal, string repositoryId, string folderId) {
    auto ctx = access.context(principal);
    Repository repo;
    if (!s.repositories.tryFind(ctx.tenant, repositoryId, repo))
      throw new NotFoundException("Repository", repositoryId);

    BrowseView view;
    view.repository = RepositoryView.from(repo, ctx.ofRepository(repo));
    PermissionLevel level;
    if (folderId.length > 0) {
      auto f = ctx.folder(folderId);
      if (f.repositoryId != repo.id)
        throw new NotFoundException("Folder", folderId);
      level = ctx.ofFolder(f);
      view.folder = FolderView.from(f, level);
      foreach (b; ctx.breadcrumbsOf(f))
        view.breadcrumbs ~= FolderView.from(b, ctx.ofFolder(b));
    } else
      level = ctx.ofRepository(repo);
    view.myPermission = cast(string) level;

    foreach (f; s.folders.findAll(ctx.tenant))
      if (f.repositoryId == repo.id && f.parentFolderId.value == folderId) {
        auto l = ctx.ofFolder(f);
        if (satisfies(l, PermissionLevel.read) || containsVisible(ctx, f))
          view.folders ~= FolderView.from(f, l);
      }
    foreach (d; s.documents.findAll(ctx.tenant))
      if (d.repositoryId == repo.id && d.folderId.value == folderId && satisfies(ctx.ofDocument(d), PermissionLevel.read))
        view.documents ~= documentView(ctx, d, s);

    if (!satisfies(level, PermissionLevel.read) && view.folders.length == 0 && view.documents.length == 0)
      throw new NotFoundException(folderId.length > 0 ? "Folder" : "Repository", folderId.length > 0 ? folderId : repositoryId);
    view.folders = sortedFolders(view.folders);
    view.documents = sortedDocuments(view.documents);
    return view;
  }

  // ── helpers ─────────────────────────────────────────────────────────────

  private Repository repositoryOf(AccessContext ctx, const ref Folder f) {
    Repository r;
    if (!s.repositories.tryFind(ctx.tenant, f.repositoryId.value, r))
      throw new NotFoundException("Repository", f.repositoryId.value);
    return r;
  }

  private string parentPathOf(AccessContext ctx, FolderId parent) {
    return ctx.folderPath(parent);
  }

  /// Save `f` under `newPath` and rewrite the paths of all descendants.
  private void relocate(AccessContext ctx, ref Folder f, string newPath) {
    auto oldPrefix = f.path ~ "/";
    auto now = nowMillis();
    foreach (d; s.folders.findAll(ctx.tenant))
      if (d.repositoryId == f.repositoryId && d.id != f.id && d.path.startsWith(oldPrefix)) {
        d.path = newPath ~ "/" ~ d.path[oldPrefix.length .. $];
        d.updatedAt = now;
        s.folders.save(d);
      }
    f.path = newPath;
    f.updatedAt = now;
    s.folders.save(f);
  }

  private bool isBelow(AccessContext ctx, FolderId candidate, FolderId root) {
    if (candidate.isEmpty)
      return false;
    if (candidate == root)
      return true;
    Folder f;
    return ctx.tryFolder(candidate.value, f) && ctx.ancestorsOf(f).canFind(root);
  }

  /// Does a folder the caller cannot read contain something he can read?
  private bool containsVisible(AccessContext ctx, const ref Folder folder) {
    foreach (f; s.folders.findAll(ctx.tenant))
      if (f.id != folder.id && f.repositoryId == folder.repositoryId && ctx.ancestorsOf(f).canFind(folder.id)
          && satisfies(ctx.ofFolder(f), PermissionLevel.read))
        return true;
    foreach (d; s.documents.findAll(ctx.tenant))
      if (d.repositoryId == folder.repositoryId && isBelow(ctx, d.folderId, folder.id)
          && satisfies(ctx.ofDocument(d), PermissionLevel.read))
        return true;
    return false;
  }
}
