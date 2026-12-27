/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.presentation.http.controllers.section;

import neko.services.portal;
import neko.services.portal.presentation.http.controllers.tenant_context;

mixin(ShowModule!());

@safe:
class SectionController : PortalTenantController {
  protected ManageSectionsUseCase useCase;

  this(ManageSectionsUseCase useCase) {
    this.useCase = useCase;
  }

  override void registerRoutes(URLRouter router) {
    super.registerRoutes(router);
    router.post("/api/v1/sections", &handleCreate);
    router.get("/api/v1/sections", &handleList);
    router.get("/api/v1/sections/*", &handleGet);
    router.put("/api/v1/sections/*", &handleUpdate);
    router.delete_("/api/v1/sections/*", &handleDelete);
  }

  override protected Json createHandler(HTTPServerRequest req) {
    auto precheck = super.createHandler(req);
    if (precheck.hasError)
      return precheck;
    auto data = precheck.data;
    CreateSectionRequest request;
    request.tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    request.pageId = serviceIdFromText!PageId(data.getString("pageId"));
    request.title = data.getString("title");
    request.sortOrder = data.getInteger("sortOrder");
    request.visible = data.getBoolean("visible", true);
    request.columns = data.getInteger("columns", 3);
    auto result = useCase.createSection(request);
    if (!result.isSuccess())
      return errorResponse(result.error, 400);
    return successResponse("Section created successfully", "Created", 201,
      Json.emptyObject.set("id", result.sectionId));
  }

  override protected Json listHandler(HTTPServerRequest req) {
    auto precheck = super.listHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto pageId = serviceIdFromText!PageId(req.headers.get("X-Page-Id", ""));
    if (!pageId.isAssigned)
      return errorResponse("Page ID is required", 400);
    auto sections = useCase.listSections(tenantId, pageId);
    return successResponse("Sections retrieved successfully", "OK", 200,
      Json.emptyObject.set("totalResults", sections.length)
        .set("resources", sections.map!(section => section.toJson()).array.toJson));
  }

  override protected Json getHandler(HTTPServerRequest req) {
    auto precheck = super.getHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto id = portalRouteId!SectionId(precheck.getString("path"), "/api/v1/sections/");
    if (!id.isAssigned)
      return errorResponse("Section ID is required", 400);
    auto section = useCase.getSection(tenantId, id);
    if (section.isNull)
      return errorResponse("Section not found", 404);
    return successResponse("Section retrieved successfully", "OK", 200, section.toJson());
  }

  override protected Json updateHandler(HTTPServerRequest req) {
    auto precheck = precheckHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto data = precheck.data;
    UpdateSectionRequest request;
    request.sectionId = portalRouteId!SectionId(precheck.getString("path"), "/api/v1/sections/");
    if (!request.sectionId.isAssigned)
      return errorResponse("Section ID is required", 400);
    request.title = data.getString("title");
    request.sortOrder = data.getInteger("sortOrder");
    request.visible = data.getBoolean("visible", true);
    request.columns = data.getInteger("columns", 3);
    auto result = useCase.updateSection(tenantId, request);
    if (!result.success)
      return errorResponse(result.message, 404);
    return successResponse("Section updated successfully", "OK", 200, Json.emptyObject);
  }

  override protected Json deleteHandler(HTTPServerRequest req) {
    auto precheck = precheckHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto id = portalRouteId!SectionId(precheck.getString("path"), "/api/v1/sections/");
    if (!id.isAssigned)
      return errorResponse("Section ID is required", 400);
    auto expectedPage = serviceIdFromText!PageId(precheck.data.getString("pageId"));
    auto result = useCase.deleteSection(tenantId, id, expectedPage);
    if (!result.success)
      return errorResponse(result.message, 404);
    return successResponse("Section deleted successfully", "No Content", 204, Json.emptyObject);
  }
}
