/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.documents.persistence.repositories.shares;

import neko.services.documents.domain;
import neko.services.documents.ports;
import neko.services.documents.persistence.records;
import neko.services.documents.persistence.repositories.tenant;

@safe:

class MemoryShareRepository : MemoryTenantRepository!Share, IShareRepository {
  this() {
    super(Collections.shares);
  }

  bool tryFindByTokenHash(string tokenHash, out Share share) {
    if (tokenHash.length == 0)
      return false;
    foreach (ref bucket; data)
      foreach (ref s; bucket)
        if (s.tokenHash == tokenHash) {
          share = s;
          return true;
        }
    return false;
  }
}

///
unittest {
  auto repo = new MemoryShareRepository;
  Share s;
  s.id = ShareId("s1");
  s.tenantId = TenantId("t1");
  s.tokenHash = "abc";
  repo.save(s);
  Share found;
  assert(repo.tryFindByTokenHash("abc", found) && found.id.value == "s1");
  assert(!repo.tryFindByTokenHash("", found) && !repo.tryFindByTokenHash("x", found));
}
