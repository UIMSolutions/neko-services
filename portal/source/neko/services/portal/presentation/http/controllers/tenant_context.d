/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.presentation.http.controllers.tenant_context;

import uim.service;
import std.algorithm : startsWith;
import std.string : indexOf;

@safe:
/// Tenant selection only. An authenticated/authorized gateway remains required.
class PortalTenantController : ManageHttpController {
  override Json precheckHandler(HTTPServerRequest req) {
    if (req is null || req.headers.get("X-Tenant-Id", "").length == 0)
      return errorResponse("Tenant ID is required", 400);
    return super.precheckHandler(req);
  }
}

/// Parse exactly one ID segment; never take resource identity from the body.
T portalRouteId(T)(string path, string prefix) {
  if (!path.startsWith(prefix))
    return T.init;
  auto value = path[prefix.length .. $];
  if (value.length == 0 || value.indexOf('/') >= 0)
    return T.init;
  return T.fromValue(value);
}

/// Invalid role arrays must be rejected, not silently turned into empty roles.
bool portalValidStringArray(Json data, string key) {
  auto field = key in data;
  if (field is null)
    return true;
  if (!(*field).isArray)
    return false;
  return (*field).toArray.all!(item => item.isString && item.getString().length > 0);
}

string[] portalReadStringArray(Json data, string key) {
  auto field = key in data;
  return field is null ? null : (*field).toArray.map!(item => item.getString()).array;
}

@safe unittest {
  import neko.services.portal.domain.types : MenuItemId;
  assert(portalRouteId!MenuItemId("/api/v1/menu-items/0009", "/api/v1/menu-items/").value == "0009");
  assert(!portalRouteId!MenuItemId("/api/v1/menu-items/a/b", "/api/v1/menu-items/").isAssigned);
  assert(!portalRouteId!MenuItemId("/api/v1/menu-items/", "/api/v1/menu-items/").isAssigned);
  assert(!portalRouteId!MenuItemId("/api/v1/sites/0009", "/api/v1/menu-items/").isAssigned);
  auto controller = new PortalTenantController();
  assert(controller.precheckHandler(null).hasError);
  assert(portalValidStringArray(parseJsonString(`{"allowedRoleIds":["0001"]}`), "allowedRoleIds"));
  assert(!portalValidStringArray(parseJsonString(`{"allowedRoleIds":[42]}`), "allowedRoleIds"));
  assert(!portalValidStringArray(parseJsonString(`{"allowedRoleIds":[""]}`), "allowedRoleIds"));
}
