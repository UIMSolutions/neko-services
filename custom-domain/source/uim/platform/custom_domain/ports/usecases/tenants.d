/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port of the tenant registry (multi tenancy).
module uim.platform.custom_domain.ports.usecases.tenants;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface IManageTenants : IManageResource!(TenantEntry, TenantEntryId, TenantInput) {
  /// Is the tenant usable (not suspended)?
  bool isActive(TenantId t);

  /// Active registered tenants (workers).
  string[] activeTenants();
}
