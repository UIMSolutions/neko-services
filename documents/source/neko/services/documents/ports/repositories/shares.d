/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.ports.repositories.shares;

import neko.services.documents.domain;
import neko.services.documents.ports.repositories.repository;

@safe:

interface IShareRepository : ITenantRepository!Share {
  /// Lookup of a link share by the SHA-256 hash of its token (across tenants).
  bool tryFindByTokenHash(string tokenHash, out Share share);
}
