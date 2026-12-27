/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.presentation.http.controllers.menu_item;

import neko.services.portal;
import neko.services.portal.presentation.http.controllers.tenant_context;

mixin(ShowModule!());

@safe:
class MenuItemController : PortalTenantController {
  protected ManageMenuItemsUseCase useCase;

  this(ManageMenuItemsUseCase useCase) {
    this.useCase = useCase;
  }

  override void registerRoutes(URLRouter router) {
    super.registerRoutes(router);
    router.post("/api/v1/menu-items", &handleCreate);
    router.get("/api/v1/menu-items", &handleList);
    router.get("/api/v1/menu-items/*", &handleGet);
    router.put("/api/v1/menu-items/*", &handleUpdate);
    router.delete_("/api/v1/menu-items/*", &handleDelete);
  }

  override protected Json createHandler(HTTPServerRequest req) {
    auto precheck = super.createHandler(req);
    if (precheck.hasError)
      return precheck;
    auto data = precheck.data;
    if (!portalValidStringArray(data, "allowedRoleIds"))
      return errorResponse("Invalid role IDs", 400);
    CreateMenuItemRequest request;
    request.tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    request.siteId = serviceIdFromText!SiteId(data.getString("siteId"));
    request.title = data.getString("title");
    request.icon = data.getString("icon");
    request.parentId = serviceIdFromText!MenuItemId(data.getString("parentId"));
    request.targetPageId = serviceIdFromText!PageId(data.getString("targetPageId"));
    request.targetUrl = data.getString("targetUrl");
    request.navigationTarget = toNavigationTarget(data.getString("navigationTarget", "inPlace"));
    request.allowedRoleIds = portalReadStringArray(data, "allowedRoleIds");
    request.sortOrder = data.getInteger("sortOrder");
    request.visible = data.getBoolean("visible", true);
    auto result = useCase.createMenuItem(request);
    if (!result.isSuccess())
      return errorResponse(result.error, 400);
    return successResponse("Menu item created successfully", "Created", 201,
      Json.emptyObject.set("id", result.menuItemId));
  }

  override protected Json listHandler(HTTPServerRequest req) {
    auto precheck = super.listHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto siteId = serviceIdFromText!SiteId(req.headers.get("X-Site-Id", ""));
    if (!siteId.isAssigned)
      return errorResponse("Site ID is required", 400);
    auto items = useCase.listMenuItems(tenantId, siteId);
    return successResponse("Menu item list retrieved successfully", "OK", 200,
      Json.emptyObject.set("totalResults", items.length)
        .set("resources", items.map!(item => item.toJson()).array.toJson));
  }

  override protected Json getHandler(HTTPServerRequest req) {
    auto precheck = super.getHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto id = portalRouteId!MenuItemId(precheck.getString("path"), "/api/v1/menu-items/");
    if (!id.isAssigned)
      return errorResponse("Menu item ID is required", 400);
    auto item = useCase.getMenuItem(tenantId, id);
    if (item.isNull)
      return errorResponse("Menu item not found", 404);
    return successResponse("Menu item retrieved successfully", "OK", 200, item.toJson());
  }

  override protected Json updateHandler(HTTPServerRequest req) {
    auto precheck = precheckHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto data = precheck.data;
    if (!portalValidStringArray(data, "allowedRoleIds"))
      return errorResponse("Invalid role IDs", 400);
    UpdateMenuItemRequest request;
    request.menuItemId = portalRouteId!MenuItemId(precheck.getString("path"), "/api/v1/menu-items/");
    if (!request.menuItemId.isAssigned)
      return errorResponse("Menu item ID is required", 400);
    request.title = data.getString("title");
    request.icon = data.getString("icon");
    request.parentId = serviceIdFromText!MenuItemId(data.getString("parentId"));
    request.targetPageId = serviceIdFromText!PageId(data.getString("targetPageId"));
    request.targetUrl = data.getString("targetUrl");
    request.navigationTarget = toNavigationTarget(data.getString("navigationTarget", "inPlace"));
    request.allowedRoleIds = portalReadStringArray(data, "allowedRoleIds");
    request.replaceAllowedRoles = ("allowedRoleIds" in data) !is null;
    request.sortOrder = data.getInteger("sortOrder");
    request.visible = data.getBoolean("visible", true);
    auto result = useCase.updateMenuItem(tenantId, request);
    if (!result.success)
      return errorResponse(result.message, 404);
    return successResponse("Menu item updated successfully", "OK", 200, Json.emptyObject);
  }

  override protected Json deleteHandler(HTTPServerRequest req) {
    auto precheck = precheckHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto id = portalRouteId!MenuItemId(precheck.getString("path"), "/api/v1/menu-items/");
    if (!id.isAssigned)
      return errorResponse("Menu item ID is required", 400);
    auto expectedSite = serviceIdFromText!SiteId(precheck.data.getString("siteId"));
    auto result = useCase.deleteMenuItem(tenantId, id, expectedSite);
    if (!result.success)
      return errorResponse(result.message, 404);
    return successResponse("Menu item deleted successfully", "OK", 200, Json.emptyObject);
  }
}
