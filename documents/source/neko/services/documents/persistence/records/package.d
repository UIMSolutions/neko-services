/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Names of the persisted collections (one snapshot file per collection).
module neko.services.documents.persistence.records;

@safe:

enum Collections : string {
  repositories = "repositories",
  folders = "folders",
  documents = "documents",
  versions = "document_versions",
  shares = "shares",
  permissions = "permissions",
  favorites = "favorites",
  users = "users",
  refreshTokens = "refresh_tokens",
}
