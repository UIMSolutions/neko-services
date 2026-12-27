/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.application.usecases.manage.tiles;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class ManageTilesUseCase {
  protected ITileRepository tileRepo;

  this(ITileRepository tileRepo) {
    this.tileRepo = tileRepo;
  }

  TileResponse createTile(CreateTileRequest req) {
    if (!req.tenantId.isAssigned)
      return TileResponse("", "Tenant ID is required");
    if (req.title.length == 0)
      return TileResponse("", "Tile title is required");
    if (req.allowedRoleIds.any!(role => role.length == 0))
      return TileResponse("", "Invalid role ID");

    auto tile = Tile(req.tenantId);
    tile.catalogId = req.catalogId;
    tile.title = req.title;
    tile.subtitle = req.subtitle;
    tile.description = req.description;
    tile.icon = req.icon;
    tile.info = req.info;
    tile.tileType = req.tileType;
    tile.appType = req.appType;
    tile.url = req.url;
    tile.appId = req.appId;
    tile.navigationTarget = req.navigationTarget;
    tile.keywords = req.keywords.dup;
    tile.allowedRoleIds = req.allowedRoleIds.map!(role => RoleId.fromValue(role)).array;
    tile.config = req.configuration;
    tile.sortOrder = 0;
    tile.visible = true;

    tileRepo.save(tile);
    return TileResponse(tile.id.value, "");
  }

  Tile getTile(TenantId tenantId, TileId id) {
    if (!tenantId.isAssigned || !id.isAssigned)
      return Tile.init;
    auto tile = tileRepo.findById(tenantId, id);
    return tile.tenantId == tenantId ? tile : Tile.init;
  }

  Tile[] listTiles(TenantId tenantId, size_t offset = 0, size_t limit = 100) {
    if (!tenantId.isAssigned)
      return null;
    return tileRepo.findByTenant(tenantId, offset, limit)
      .filter!(tile => tile.tenantId == tenantId).array;
  }

  Tile[] listByCatalog(TenantId tenantId, CatalogId catalogId) {
    if (!tenantId.isAssigned || !catalogId.isAssigned)
      return null;
    return tileRepo.findByCatalog(tenantId, catalogId);
  }

  Tile[] searchTiles(TenantId tenantId, string query, size_t offset = 0, size_t limit = 100) {
    if (!tenantId.isAssigned)
      return null;
    return tileRepo.search(tenantId, query, offset, limit);
  }

  UsecaseResult updateTile(TenantId tenantId, UpdateTileRequest req) {
    auto tile = getTile(tenantId, req.tileId);
    if (tile.isNull)
      return UsecaseResult(false, "", "Tile not found");
    if (req.allowedRoleIds.any!(role => role.length == 0))
      return UsecaseResult(false, "", "Invalid role ID");

    tile.title = req.title.length > 0 ? req.title : tile.title;
    tile.subtitle = req.subtitle;
    tile.description = req.description;
    tile.icon = req.icon;
    tile.info = req.info;
    tile.tileType = req.tileType;
    tile.appType = req.appType;
    tile.url = req.url;
    tile.appId = req.appId;
    tile.navigationTarget = req.navigationTarget;
    tile.keywords = req.keywords.dup;
    if (req.replaceAllowedRoles)
      tile.allowedRoleIds = req.allowedRoleIds.map!(role => RoleId.fromValue(role)).array;
    tile.config = req.configuration;
    tile.update();
    tileRepo.update(tile);
    return UsecaseResult(true, tile.id.value, "Tile updated successfully.");
  }

  UsecaseResult deleteTile(TenantId tenantId, TileId id) {
    auto tile = getTile(tenantId, id);
    if (tile.isNull)
      return UsecaseResult(false, "", "Tile not found");

    tileRepo.removeById(tenantId, id);
    return UsecaseResult(true, id.value, "Tile deleted successfully.");
  }
}

@safe unittest {
  auto repo = new TileRepository();
  auto useCase = new ManageTilesUseCase(repo);
  auto a = TenantId.fromValue("tenant-a");
  auto b = TenantId.fromValue("tenant-b");
  auto id = TileId.fromValue("00042");
  auto catalog = CatalogId.fromValue("0007");

  auto tileA = Tile(a, id);
  tileA.catalogId = catalog;
  tileA.title = "Alpha";
  tileA.keywords = ["private-a"];
  auto tileB = Tile(b, id);
  tileB.catalogId = catalog;
  tileB.title = "Beta";
  repo.save(tileA);
  repo.save(tileB);

  assert(useCase.getTile(a, id).title == "Alpha");
  assert(useCase.getTile(a, id).toJson().getString("tileType") == "static");
  assert(useCase.getTile(b, id).title == "Beta");
  assert(useCase.getTile(TenantId.init, id).isNull);
  assert(useCase.listTiles(TenantId.init).length == 0);
  assert(useCase.listByCatalog(a, catalog).length == 1);
  assert(useCase.searchTiles(a, "private-a").length == 1);
  assert(useCase.searchTiles(b, "private-a").length == 0);
  assert(useCase.searchTiles(a, "Alpha", 1, 1).length == 0);
  assert(repo.countByCatalog(a, catalog) == 1);

  UpdateTileRequest update;
  update.tileId = id;
  update.title = "Changed";
  update.allowedRoleIds = ["0009"];
  update.replaceAllowedRoles = true;
  assert(!useCase.updateTile(TenantId.init, update).success);
  assert(useCase.updateTile(a, update).success);
  assert(useCase.getTile(a, id).allowedRoleIds[0].value == "0009");
  assert(useCase.getTile(b, id).title == "Beta");
  update.replaceAllowedRoles = false;
  update.allowedRoleIds = null;
  assert(useCase.updateTile(a, update).success);
  assert(useCase.getTile(a, id).allowedRoleIds[0].value == "0009");
  update.replaceAllowedRoles = true;
  update.allowedRoleIds = [""];
  assert(!useCase.updateTile(a, update).success);
  assert(useCase.getTile(a, id).allowedRoleIds[0].value == "0009");
  assert(!useCase.deleteTile(TenantId.init, id).success);
  assert(useCase.deleteTile(a, id).success);
  assert(useCase.getTile(a, id).isNull);
  assert(useCase.getTile(b, id).title == "Beta");

  repo.removeByCatalog(a, catalog);
  assert(repo.countByCatalog(b, catalog) == 1);

  CreateTileRequest request;
  request.title = "New";
  assert(!useCase.createTile(request).isSuccess());
  request.tenantId = a;
  request.catalogId = catalog;
  request.allowedRoleIds = [""];
  assert(!useCase.createTile(request).isSuccess());
  request.allowedRoleIds = ["001"];
  auto created = useCase.createTile(request);
  assert(created.isSuccess());
  auto createdId = TileId.fromValue(created.tileId);
  assert(useCase.getTile(a, createdId).allowedRoleIds[0].value == "001");
  assert(useCase.getTile(b, createdId).isNull);
}
