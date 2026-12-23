/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Metadata of a file in the file storage; the bytes live in a blob storage.
module uim.platform.portal.domain.entities.stored_file;

import uim.platform.portal.domain.types;

@safe:

struct StoredFile {
  FileId id;
  /// Original file name, sanitized (no directories).
  string name;
  /// Virtual folder ("", "images", "docs/2026"), for grouping only.
  string folder;
  string contentType = "application/octet-stream";
  ulong size;
  /// Hex SHA-256 of the content.
  string sha256;
  UserId ownerId;
  string ownerName;
  long uploadedAt;
  /// Key of the content in the blob storage.
  string storageKey;
}
