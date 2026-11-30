/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Access control entries on repositories, folders and documents.
module neko.services.documents.application.usecases.permissions;

import std.algorithm : sort;
import std.string : strip;
import std.uni : icmp, sicmp;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.ports;

@safe:

class PermissionService : IPermissionUseCase {
  private Stores s;
  private AccessService access;

  this(Stores stores, AccessService access) {
    s = stores;
    this.access = access;
  }

  PermissionView[] list(const Principal principal, string resourceType, string resourceId) {
    auto ctx = access.context(principal);
    PermissionView[] views;
    if (resourceId.length > 0) {
      auto type = parseType(resourceType);
      string name;
      AccessContext.demand(levelOn(ctx, type, resourceId, name), PermissionLevel.admin, "see the permissions");
      foreach (p; s.permissions.findAll(ctx.tenant))
        if (p.resourceType == type && p.resourceId == resourceId)
          views ~= PermissionView.from(p, name);
    } else {
      foreach (p; s.permissions.findAll(ctx.tenant)) {
        string name;
        PermissionLevel level;
        try
          level = levelOn(ctx, p.resourceType, p.resourceId, name);
        catch (NotFoundException)
          continue;
        if (satisfies(level, PermissionLevel.admin) || sicmp(p.userName, ctx.userName) == 0)
          views ~= PermissionView.from(p, name);
      }
    }
    views.sort!((a, b) => icmp(a.resourceName ~ a.userName, b.resourceName ~ b.userName) < 0);
    return views;
  }

  PermissionView grant(const Principal principal, PermissionInput input) {
    auto ctx = access.context(principal);
    string name;
    auto mine = levelOn(ctx, input.resourceType, input.resourceId, name);
    AccessContext.demand(mine, PermissionLevel.admin, "grant permissions");
    // nobody can grant more than he has (owner can grant owner)
    AccessContext.demand(mine, input.level, "grant '" ~ cast(string) input.level ~ "'");

    auto now = nowMillis();
    Permission p;
    bool exists;
    foreach (existing; s.permissions.findAll(ctx.tenant))
      if (existing.resourceType == input.resourceType && existing.resourceId == input.resourceId
          && sicmp(existing.userName, input.userName.strip) == 0) {
        p = existing;
        exists = true;
      }
    if (!exists) {
      p.id = PermissionId(newId());
      p.tenantId = ctx.tenant;
      p.resourceType = input.resourceType;
      p.resourceId = input.resourceId;
      p.userName = input.userName.strip;
      p.createdBy = ctx.user;
      p.createdAt = now;
    }
    p.level = input.level;
    p.updatedAt = now;
    ensureValid(p);
    s.permissions.save(p);
    return PermissionView.from(p, name);
  }

  void revoke(const Principal principal, string id) {
    auto ctx = access.context(principal);
    Permission p;
    if (!s.permissions.tryFind(ctx.tenant, id, p))
      throw new NotFoundException("Permission", id);
    string name;
    auto mine = levelOn(ctx, p.resourceType, p.resourceId, name);
    AccessContext.demand(mine, PermissionLevel.admin, "revoke permissions");
    AccessContext.demand(mine, p.level, "revoke a '" ~ cast(string) p.level ~ "' grant");
    s.permissions.remove(ctx.tenant, id);
  }

  EffectivePermission effective(const Principal principal, string resourceType, string resourceId) {
    auto ctx = access.context(principal);
    auto type = parseType(resourceType);
    string name;
    auto level = levelOn(ctx, type, resourceId, name);
    EffectivePermission e;
    e.resourceType = cast(string) type;
    e.resourceId = resourceId;
    e.level = cast(string) level;
    e.canRead = satisfies(level, PermissionLevel.read);
    e.canWrite = satisfies(level, PermissionLevel.write);
    e.canAdmin = satisfies(level, PermissionLevel.admin);
    return e;
  }

  /// Caller's level on a resource; throws NotFound if it does not exist or is invisible.
  private PermissionLevel levelOn(AccessContext ctx, ResourceType type, string id, out string name) {
    final switch (type) {
    case ResourceType.repository:
      Repository r;
      if (!s.repositories.tryFind(ctx.tenant, id, r))
        throw new NotFoundException("Repository", id);
      name = r.name;
      return ctx.ofRepository(r);
    case ResourceType.folder:
      auto f = ctx.folder(id);
      name = f.path;
      return ctx.ofFolder(f);
    case ResourceType.document:
      auto d = ctx.document(id);
      name = d.name;
      return ctx.ofDocument(d);
    }
  }

  private static ResourceType parseType(string raw) {
    if (!isMember!ResourceType(raw))
      throw new ValidationException("resourceType must be one of: repository, folder, document");
    return parseMember!ResourceType(raw, ResourceType.document);
  }
}
