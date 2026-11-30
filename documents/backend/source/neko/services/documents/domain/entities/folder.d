/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.domain.entities.folder;

import neko.services.documents.domain.entities.base;
import neko.services.documents.domain.types;

@safe:

/// Hierarchical folder inside a repository.
struct Folder {
  mixin TenantScoped!FolderId;

  RepositoryId repositoryId;
  /// empty for a folder at the repository root
  FolderId parentFolderId;
  string name;
  string description;
  /// Materialized path, e.g. "/Contracts/2026" (kept in sync on rename / move).
  string path;

  bool isRoot() const pure nothrow @nogc {
    return parentFolderId.isEmpty;
  }
}
