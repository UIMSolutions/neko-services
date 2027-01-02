/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Personal bookmarks of folders, documents and repositories.
module neko.services.documents.application.usecases.favorites;

import std.algorithm : sort;
import std.uni : icmp;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.ports;

@safe:

class FavoriteService : IFavoriteUseCase {
  private Stores s;
  private AccessService access;

  this(Stores stores, AccessService access) {
    s = stores;
    this.access = access;
  }

  FavoriteView[] list(const Principal principal) {
    auto ctx = access.context(principal);
    FavoriteView[] views;
    foreach (f; s.favorites.findAll(ctx.tenant))
      if (f.userId == ctx.user) {
        FavoriteView v;
        if (describe(ctx, f.resourceType, f.resourceId, v)) {
          v.id = f.id.value;
          v.createdAt = f.createdAt;
          views ~= v;
        }
      }
    views.sort!((a, b) => icmp(a.name, b.name) < 0);
    return views;
  }

  FavoriteView add(const Principal principal, string resourceType, string resourceId) {
    auto ctx = access.context(principal);
    if (!isMember!ResourceType(resourceType))
      throw new ValidationException("resourceType must be one of: repository, folder, document");
    auto type = parseMember!ResourceType(resourceType, ResourceType.document);
    FavoriteView v;
    if (!describe(ctx, type, resourceId, v))
      throw new NotFoundException(resourceType, resourceId);
    foreach (f; s.favorites.findAll(ctx.tenant))
      if (f.userId == ctx.user && f.resourceType == type && f.resourceId == resourceId) {
        v.id = f.id.value;
        v.createdAt = f.createdAt;
        return v; // idempotent
      }
    Favorite f;
    f.id = FavoriteId(newId());
    f.tenantId = ctx.tenant;
    f.userId = ctx.user;
    f.resourceType = type;
    f.resourceId = resourceId;
    f.createdBy = ctx.user;
    f.createdAt = f.updatedAt = nowMillis();
    s.favorites.save(f);
    v.id = f.id.value;
    v.createdAt = f.createdAt;
    return v;
  }

  void remove(const Principal principal, string id) {
    auto ctx = access.context(principal);
    Favorite f;
    if (!s.favorites.tryFind(ctx.tenant, id, f) || f.userId != ctx.user)
      throw new NotFoundException("Favorite", id);
    s.favorites.remove(ctx.tenant, id);
  }

  /// Fill name / path of a favorite target; false if it is gone or no longer readable.
  private bool describe(AccessContext ctx, ResourceType type, string id, ref FavoriteView v) {
    v.resourceType = cast(string) type;
    v.resourceId = id;
    try {
      final switch (type) {
      case ResourceType.repository:
        auto r = ctx.repository(id);
        v.repositoryId = r.id.value;
        v.name = r.name;
        v.path = "/";
        break;
      case ResourceType.folder:
        auto f = ctx.folder(id);
        v.repositoryId = f.repositoryId.value;
        v.name = f.name;
        v.path = f.path;
        break;
      case ResourceType.document:
        auto d = ctx.document(id);
        v.repositoryId = d.repositoryId.value;
        v.name = d.name;
        v.path = childPath(ctx.folderPath(d.folderId), d.name);
        break;
      }
      return true;
    } catch (NotFoundException) {
      return false;
    }
  }
}
