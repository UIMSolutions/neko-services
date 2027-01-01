/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The members every tenant scoped entity has. Timestamps are std time
/// (hnsecs since 0001-01-01 UTC).
module uim.platform.custom_domain.domain.entities.base;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;

mixin(ShowModule!());

@safe:

mixin template TenantEntity(TId) {
  TenantId tenantId;
  TId id;
  UserId createdBy;
  long createdAt;
  UserId updatedBy;
  long updatedAt;

  bool isNull() const {
    return id.isNull;
  }
}
