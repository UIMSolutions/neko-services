/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Removal of aggregates together with everything that depends on them
/// (versions, content, shares, permissions, favorites).
module neko.services.documents.application.services.cascade;

import neko.services.documents.domain;
import neko.services.documents.application.services.stores;

@safe:

class CascadeService {
  private Stores s;

  this(Stores stores) {
    s = stores;
  }

  void removeDocument(const ref Document d) {
    auto tenant = d.tenantId;
    foreach (v; s.versions.findAll(tenant))
      if (v.documentId == d.id) {
        if (v.contentKey.length > 0)
          s.content.remove(v.contentKey);
        s.versions.remove(tenant, v.id.value);
      }
    s.shares.removeWhere(tenant, (const ref Share x) => x.documentId == d.id);
    removeReferences(tenant, ResourceType.document, d.id.value);
    s.documents.remove(tenant, d.id.value);
  }

  /// Remove a folder, all folders below it and all their documents.
  void removeFolderTree(const ref Folder root) {
    auto tenant = root.tenantId;
    auto all = s.folders.findAll(tenant);
    bool[string] doomed = [root.id.value: true];
    // fixed point over the parent relation (folders arrive unordered)
    bool changed = true;
    while (changed) {
      changed = false;
      foreach (f; all)
        if (f.id.value !in doomed && f.parentFolderId.value in doomed) {
          doomed[f.id.value] = true;
          changed = true;
        }
    }
    foreach (d; s.documents.findAll(tenant))
      if (d.folderId.value in doomed)
        removeDocument(d);
    foreach (id, _; doomed) {
      removeReferences(tenant, ResourceType.folder, id);
      s.folders.remove(tenant, id);
    }
  }

  void removeRepository(const ref Repository r) {
    auto tenant = r.tenantId;
    foreach (d; s.documents.findAll(tenant))
      if (d.repositoryId == r.id)
        removeDocument(d);
    foreach (f; s.folders.findAll(tenant))
      if (f.repositoryId == r.id) {
        removeReferences(tenant, ResourceType.folder, f.id.value);
        s.folders.remove(tenant, f.id.value);
      }
    removeReferences(tenant, ResourceType.repository, r.id.value);
    s.repositories.remove(tenant, r.id.value);
  }

  private void removeReferences(TenantId tenant, ResourceType type, string id) {
    s.permissions.removeWhere(tenant, (const ref Permission p) => p.resourceType == type && p.resourceId == id);
    s.favorites.removeWhere(tenant, (const ref Favorite f) => f.resourceType == type && f.resourceId == id);
  }
}
