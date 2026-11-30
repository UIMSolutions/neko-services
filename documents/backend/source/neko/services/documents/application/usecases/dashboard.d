/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Key figures of the caller's tenant (only what the caller may read).
module neko.services.documents.application.usecases.dashboard;

import std.algorithm : sort;
import neko.services.documents.domain;
import neko.services.documents.application.dtos;
import neko.services.documents.application.services;
import neko.services.documents.application.usecases.support;
import neko.services.documents.ports;

@safe:

class DashboardService : IDashboardUseCase {
  private Stores s;
  private AccessService access;

  this(Stores stores, AccessService access) {
    s = stores;
    this.access = access;
  }

  DashboardDto summary(const Principal principal) {
    auto ctx = access.context(principal);
    auto now = nowMillis();
    DashboardDto dto;

    foreach (r; s.repositories.findAll(ctx.tenant))
      if (satisfies(ctx.ofRepository(r), PermissionLevel.read))
        dto.repositories++;
    foreach (f; s.folders.findAll(ctx.tenant))
      if (satisfies(ctx.ofFolder(f), PermissionLevel.read))
        dto.folders++;

    size_t[string] byStatus;
    Document[] readable;
    bool[string] readableIds;
    foreach (d; s.documents.findAll(ctx.tenant))
      if (satisfies(ctx.ofDocument(d), PermissionLevel.read)) {
        readable ~= d;
        readableIds[d.id.value] = true;
        byStatus[cast(string) d.status]++;
        if (d.isCheckedOut) {
          dto.checkedOut++;
          if (d.checkedOutBy == ctx.user)
            dto.myCheckouts ~= documentView(ctx, d, s);
        }
      }
    dto.documents = readable.length;
    dto.checkedOutByMe = dto.myCheckouts.length;
    foreach (status; [DocumentStatus.draft, DocumentStatus.active, DocumentStatus.checkedOut, DocumentStatus.archived])
      dto.documentsByStatus ~= StatusCount(cast(string) status, byStatus.get(cast(string) status, 0));

    foreach (v; s.versions.findAll(ctx.tenant))
      if (v.documentId.value in readableIds) {
        dto.versions++;
        dto.storageBytes += v.fileSize;
      }
    foreach (sh; s.shares.findAll(ctx.tenant))
      if (sh.isUsable(now) && sh.documentId.value in readableIds)
        dto.activeShares++;
    foreach (f; s.favorites.findAll(ctx.tenant))
      if (f.userId == ctx.user)
        dto.favorites++;

    readable.sort!((a, b) => a.updatedAt > b.updatedAt);
    foreach (d; readable[0 .. readable.length < 10 ? readable.length : 10])
      dto.recentDocuments ~= documentView(ctx, d, s);
    return dto;
  }
}
