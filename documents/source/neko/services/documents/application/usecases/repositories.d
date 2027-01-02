/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Repository administration.
module neko.services.documents.application.usecases.repositories;

import std.algorithm : map, sort;
import std.array : array;
import std.string : strip;
import std.uni : icmp;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.application.usecases.support;
import neko.services.documents.ports;

@safe:

class RepositoryService : IRepositoryUseCase {
  private Stores s;
  private AccessService access;
  private CascadeService cascade;

  this(Stores stores, AccessService access, CascadeService cascade) {
    s = stores;
    this.access = access;
    this.cascade = cascade;
  }

  RepositoryView[] list(const Principal principal) {
    auto ctx = access.context(principal);
    RepositoryView[] views;
    foreach (r; s.repositories.findAll(ctx.tenant)) {
      auto level = ctx.ofRepository(r);
      if (satisfies(level, PermissionLevel.read) || hasVisibleContent(ctx, r))
        views ~= withStatistics(ctx, r, level);
    }
    views.sort!((a, b) => icmp(a.name, b.name) < 0);
    return views;
  }

  RepositoryView get(const Principal principal, string id) {
    auto ctx = access.context(principal);
    Repository r;
    if (!s.repositories.tryFind(ctx.tenant, id, r))
      throw new NotFoundException("Repository", id);
    auto level = ctx.ofRepository(r);
    if (!satisfies(level, PermissionLevel.read) && !hasVisibleContent(ctx, r))
      throw new NotFoundException("Repository", id);
    return withStatistics(ctx, r, level);
  }

  RepositoryView create(const Principal principal, RepositoryInput input) {
    auto ctx = access.context(principal);
    principal.require(Scope.admin);
    auto now = nowMillis();
    Repository r;
    r.id = RepositoryId(newId());
    r.tenantId = ctx.tenant;
    r.createdBy = ctx.user;
    r.createdAt = now;
    r.updatedAt = now;
    apply(r, input);
    ensureValid(r);
    ensureUniqueName(ctx.tenant, r.name, "");
    s.repositories.save(r);
    return withStatistics(ctx, r, ctx.ofRepository(r));
  }

  RepositoryView update(const Principal principal, string id, RepositoryInput input) {
    auto ctx = access.context(principal);
    auto r = ctx.repository(id);
    AccessContext.demand(ctx.ofRepository(r), PermissionLevel.admin, "change the repository");
    apply(r, input);
    ensureValid(r);
    ensureUniqueName(ctx.tenant, r.name, r.id.value);
    r.updatedAt = nowMillis();
    s.repositories.save(r);
    return withStatistics(ctx, r, ctx.ofRepository(r));
  }

  RepositoryView setStatus(const Principal principal, string id, RepositoryStatus status) {
    auto ctx = access.context(principal);
    auto r = ctx.repository(id);
    AccessContext.demand(ctx.ofRepository(r), PermissionLevel.admin, "change the repository status");
    if (!isMember!RepositoryStatus(cast(string) status))
      throw new ValidationException("status must be one of: active, inactive, archived");
    r.status = status;
    r.updatedAt = nowMillis();
    s.repositories.save(r);
    return withStatistics(ctx, r, ctx.ofRepository(r));
  }

  void remove(const Principal principal, string id, bool force) {
    auto ctx = access.context(principal);
    auto r = ctx.repository(id);
    AccessContext.demand(ctx.ofRepository(r), PermissionLevel.owner, "delete the repository");
    if (!force) {
      foreach (f; s.folders.findAll(ctx.tenant))
        if (f.repositoryId == r.id)
          throw new ConflictException("Repository is not empty (use force=true to delete its contents)");
      foreach (d; s.documents.findAll(ctx.tenant))
        if (d.repositoryId == r.id)
          throw new ConflictException("Repository is not empty (use force=true to delete its contents)");
    }
    cascade.removeRepository(r);
  }

  private static void apply(ref Repository r, const ref RepositoryInput input) {
    r.name = input.name.strip;
    r.description = input.description.strip;
    r.maxFileSize = input.maxFileSize;
    r.allowedFileTypes = normalizeExtensions(input.allowedFileTypes);
  }

  private void ensureUniqueName(TenantId tenant, string name, string excludeId) {
    foreach (other; s.repositories.findAll(tenant))
      if (other.id.value != excludeId && sameName(other.name, name))
        throw new ConflictException("A repository named '" ~ other.name ~ "' already exists");
  }

  /// A caller without read access on the repository still sees it when a
  /// folder or document inside was granted to him.
  private bool hasVisibleContent(AccessContext ctx, const ref Repository r) {
    foreach (f; s.folders.findAll(ctx.tenant))
      if (f.repositoryId == r.id && satisfies(ctx.ofFolder(f), PermissionLevel.read))
        return true;
    foreach (d; s.documents.findAll(ctx.tenant))
      if (d.repositoryId == r.id && satisfies(ctx.ofDocument(d), PermissionLevel.read))
        return true;
    return false;
  }

  private RepositoryView withStatistics(AccessContext ctx, const ref Repository r, PermissionLevel level) {
    auto v = RepositoryView.from(r, level);
    foreach (f; s.folders.findAll(ctx.tenant))
      if (f.repositoryId == r.id)
        v.folderCount++;
    bool[string] docs;
    foreach (d; s.documents.findAll(ctx.tenant))
      if (d.repositoryId == r.id) {
        v.documentCount++;
        docs[d.id.value] = true;
      }
    foreach (ver; s.versions.findAll(ctx.tenant))
      if (ver.documentId.value in docs)
        v.storageBytes += ver.fileSize;
    return v;
  }
}
