/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port of the tenant registry (multi tenancy).
module uim.platform.translation.ports.usecases.tenants;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

interface IManageTenants : IManageResource!(TenantEntry, TenantEntryId, TenantInput) {
  /// Is the tenant usable (not suspended)?
  bool isActive(TenantId t);

  /// Active registered tenants (workers).
  string[] activeTenants();
}
