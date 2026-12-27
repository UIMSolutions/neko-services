/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.presentation.http.controllers.tile;

import neko.services.portal;
import std.algorithm : startsWith;
import std.string : indexOf;

mixin(ShowModule!());

@safe:
class TileController : ManageHttpController {
  protected ManageTilesUseCase useCase;

  this(ManageTilesUseCase useCase) {
    this.useCase = useCase;
  }

  override void registerRoutes(URLRouter router) {
    super.registerRoutes(router);
    router.post("/api/v1/tiles", &handleCreate);
    router.get("/api/v1/tiles", &handleList);
    router.get("/api/v1/tiles/search", &handleSearch);
    router.get("/api/v1/tiles/*", &handleGet);
    router.put("/api/v1/tiles/*", &handleUpdate);
    router.delete_("/api/v1/tiles/*", &handleDelete);
  }

  // Never use the Framework's default-tenant fallback for tile operations.
  // This is a tenant selector, not authentication: production deployment
  // still requires a verified identity and authorization at the boundary.
  override Json precheckHandler(HTTPServerRequest req) {
    if (req is null || req.headers.get("X-Tenant-Id", "").length == 0)
      return errorResponse("Tenant ID is required", 400);
    return super.precheckHandler(req);
  }

  override protected Json createHandler(HTTPServerRequest req) {
    auto precheck = super.createHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto data = precheck.data;
    if (!validStringArray(data, "allowedRoleIds") || !validStringArray(data, "keywords"))
      return errorResponse("Invalid tile array field", 400);

    CreateTileRequest request;
    request.tenantId = tenantId;
    request.catalogId = serviceIdFromText!CatalogId(data.getString("catalogId"));
    request.title = data.getString("title");
    request.subtitle = data.getString("subtitle");
    request.description = data.getString("description");
    request.icon = data.getString("icon");
    request.info = data.getString("info");
    request.tileType = toTileType(data.getString("tileType", "static"));
    request.appType = toAppType(data.getString("appType", "url"));
    request.url = data.getString("url");
    request.appId = data.getString("appId");
    request.navigationTarget = toNavigationTarget(data.getString("navigationTarget", "inPlace"));
    request.keywords = readStringArray(data, "keywords");
    request.allowedRoleIds = readStringArray(data, "allowedRoleIds");
    request.configuration = parseTileConfig(data);

    auto result = useCase.createTile(request);
    if (!result.isSuccess())
      return errorResponse(result.error, 400);
    return successResponse("Tile created successfully", "Created", 201,
      Json.emptyObject.set("id", result.tileId));
  }

  override protected Json listHandler(HTTPServerRequest req) {
    auto precheck = super.listHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    return tileListResponse(useCase.listTiles(tenantId));
  }

  protected Json searchHandler(HTTPServerRequest req) {
    auto precheck = super.getHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    return tileListResponse(useCase.searchTiles(tenantId, req.headers.get("X-Search-Query", "")));
  }

  mixin(HandleTemplate!("handleSearch", "searchHandler"));

  override protected Json getHandler(HTTPServerRequest req) {
    auto precheck = super.getHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto tileId = tileIdFromPath(precheck.getString("path"));
    if (!tileId.isAssigned)
      return errorResponse("Tile ID is required", 400);
    auto tile = useCase.getTile(tenantId, tileId);
    if (tile.isNull)
      return errorResponse("Tile not found", 404);
    return successResponse("Tile retrieved successfully", "Retrieved", 200, tile.toJson());
  }

  override protected Json updateHandler(HTTPServerRequest req) {
    auto precheck = super.updateHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto tileId = tileIdFromPath(precheck.getString("path"));
    if (!tileId.isAssigned)
      return errorResponse("Tile ID is required", 400);
    auto data = precheck.data;
    if (!validStringArray(data, "allowedRoleIds") || !validStringArray(data, "keywords"))
      return errorResponse("Invalid tile array field", 400);

    UpdateTileRequest request;
    request.tileId = tileId;
    request.title = data.getString("title");
    request.subtitle = data.getString("subtitle");
    request.description = data.getString("description");
    request.icon = data.getString("icon");
    request.info = data.getString("info");
    request.tileType = toTileType(data.getString("tileType", "static"));
    request.appType = toAppType(data.getString("appType", "url"));
    request.url = data.getString("url");
    request.appId = data.getString("appId");
    request.navigationTarget = toNavigationTarget(data.getString("navigationTarget", "inPlace"));
    request.keywords = readStringArray(data, "keywords");
    request.allowedRoleIds = readStringArray(data, "allowedRoleIds");
    request.replaceAllowedRoles = ("allowedRoleIds" in data) !is null;
    request.configuration = parseTileConfig(data);

    auto result = useCase.updateTile(tenantId, request);
    if (!result.success)
      return errorResponse(result.message, 404);
    return successResponse(result.message, 200, Json.emptyObject.set("id", result.id));
  }

  override protected Json deleteHandler(HTTPServerRequest req) {
    // The base delete handler expects an ID not supplied by its precheck;
    // perform the same precheck and require a validated route ID ourselves.
    auto precheck = precheckHandler(req);
    if (precheck.hasError)
      return precheck;
    auto tenantId = serviceIdFromText!TenantId(precheck.getString("tenantId"));
    auto tileId = tileIdFromPath(precheck.getString("path"));
    if (!tileId.isAssigned)
      return errorResponse("Tile ID is required", 400);
    auto result = useCase.deleteTile(tenantId, tileId);
    if (!result.success)
      return errorResponse(result.message, 404);
    return successResponse(result.message, 204);
  }
}

private TileId tileIdFromPath(string path) {
  enum prefix = "/api/v1/tiles/";
  if (!path.startsWith(prefix))
    return TileId.init;
  auto id = path[prefix.length .. $];
  if (id.length == 0 || id.indexOf('/') >= 0 || id == "search")
    return TileId.init;
  return TileId.fromValue(id);
}

private Json tileListResponse(Tile[] tiles) {
  return successResponse("Tiles retrieved successfully", "OK", 200,
    Json.emptyObject.set("totalResults", tiles.length)
      .set("resources", tiles.map!(tile => tile.toJson()).array.toJson));
}

private bool validStringArray(Json data, string key) {
  auto field = key in data;
  if (field is null)
    return true;
  if (!(*field).isArray)
    return false;
  return (*field).toArray.all!(item => item.isString && item.getString().length > 0);
}

private string[] readStringArray(Json data, string key) {
  auto field = key in data;
  return field is null ? null : (*field).toArray.map!(item => item.getString()).array;
}

private TileConfiguration parseTileConfig(Json data) {
  auto field = "configuration" in data;
  if (field is null || !(*field).isObject)
    return TileConfiguration.init;
  auto c = *field;
  return TileConfiguration(c.getString("serviceUrl"), c.getString("serviceRefreshInterval"),
    c.getString("numberUnit"), c.getString("targetNumber"),
    c.getString("indicatorColor"), c.getString("sizeBehavior"));
}

@safe unittest {
  assert(tileIdFromPath("/api/v1/tiles/00042").value == "00042");
  assert(!tileIdFromPath("/api/v1/tiles/").isAssigned);
  assert(!tileIdFromPath("/api/v1/tiles/search").isAssigned);
  assert(!tileIdFromPath("/api/v1/tiles/a/b").isAssigned);
  assert(!tileIdFromPath("/api/v1/pages/00042").isAssigned);
  auto controller = new TileController(new ManageTilesUseCase(new TileRepository()));
  assert(controller.precheckHandler(null).hasError);
  assert(validStringArray(parseJsonString(`{"allowedRoleIds":["0001"]}`), "allowedRoleIds"));
  assert(!validStringArray(parseJsonString(`{"allowedRoleIds":[""]}`), "allowedRoleIds"));
  assert(!validStringArray(parseJsonString(`{"allowedRoleIds":[42]}`), "allowedRoleIds"));
  assert(!validStringArray(parseJsonString(`{"allowedRoleIds":"0001"}`), "allowedRoleIds"));
}
