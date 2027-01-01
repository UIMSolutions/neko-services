/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Generic driving port of a maintained resource (create, update, read,
/// list, delete). Every call takes the caller, whose scopes the use case
/// checks (Admin).
module uim.platform.translation.ports.usecases.resources;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

interface IManageResource(TEntity, TId, TInput) {
  TEntity create(CreateCommand!TInput c);
  TEntity update(UpdateCommand!TInput c);
  /// The entity, or notFound (also if it is not visible to the caller).
  TEntity get(TenantId t, TId id, const Caller caller);
  /// The entities visible to the caller.
  TEntity[] list(TenantId t, const Caller caller);
  void remove(TenantId t, TId id, const Caller caller);
}
