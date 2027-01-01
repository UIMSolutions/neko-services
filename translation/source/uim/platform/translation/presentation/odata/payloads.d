/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Readers of a validated payload (see ODataEngine.validatePayload).
module uim.platform.translation.presentation.odata.payloads;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.infrastructure.configuration;
import uim.platform.translation.ports;
import uim.platform.translation.presentation;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

TenantId tenantOf(const RequestContext ctx) {
  return TenantId(ctx.tenantId);
}

UserId actorOf(const RequestContext ctx) {
  return UserId(ctx.actor);
}

string textOf(Json p, string key) {
  return key in p && p[key].type == Json.Type.string ? p[key].get!string : "";
}

bool boolOf(Json p, string key, bool fallback = false) {
  return key in p && p[key].type == Json.Type.bool_ ? p[key].get!bool : fallback;
}

long longOf(Json p, string key) {
  return key in p && p[key].type == Json.Type.int_ ? p[key].get!long : 0;
}

string[] textsOf(Json p, string key) @trusted {
  string[] values;
  if (key in p && p[key].type == Json.Type.array)
    foreach (v; p[key])
      if (v.type == Json.Type.string)
        values ~= v.get!string;
  return values;
}

/// Present (incl. null → "") or unset.
Patch!string textPatch(Json p, string key) {
  Patch!string r;
  if (key in p)
    r = textOf(p, key);
  return r;
}

Patch!bool boolPatch(Json p, string key) {
  Patch!bool r;
  if (key in p && p[key].type == Json.Type.bool_)
    r = p[key].get!bool;
  return r;
}
