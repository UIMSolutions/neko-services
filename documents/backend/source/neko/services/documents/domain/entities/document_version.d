/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.domain.entities.document_version;

import neko.services.documents.domain.entities.base;
import neko.services.documents.domain.enumerations;
import neko.services.documents.domain.types;

@safe:

/// Immutable snapshot of a document's content.
struct DocumentVersion {
  mixin TenantScoped!DocumentVersionId;

  DocumentId documentId;
  int major;
  int minor;
  /// "major.minor"
  string label;
  VersionStatus status = VersionStatus.current;
  string fileName;
  string mimeType;
  long fileSize;
  /// hex SHA-256 of the content
  string checksum;
  string comment;
  /// key of the content in the content store
  string contentKey;
  string createdByName;
}
