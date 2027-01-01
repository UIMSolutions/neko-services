/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: the own settings of a tenant.
module uim.platform.custom_domain.ports.usecases.settings;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

interface IManageSettings {
  /// The settings, empty if the tenant has none. Read.
  TenantSettings get(TenantId t, const Caller caller);
  /// Change the sent members. Admin.
  TenantSettings update(TenantId t, const Changes!TenantSettingsInput changes, const Caller caller);
}
