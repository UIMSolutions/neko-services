/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.tiles;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class TileRepository : TenantRepository!(Tile, TileId), ITileRepository {
  size_t countByCatalog(TenantId tenantId, CatalogId catalogId) {
    return findByCatalog(tenantId, catalogId, 0, 0).length;
  }

  Tile[] filterByCatalog(Tile[] tiles, CatalogId catalogId) {
    if (!catalogId.isAssigned)
      return null;
    return tiles.filter!(t => t.catalogId == catalogId).array;
  }

  Tile[] findByCatalog(TenantId tenantId, CatalogId catalogId, size_t offset = 0, size_t limit = 100) {
    if (!tenantId.isAssigned || !catalogId.isAssigned)
      return null;
    Tile[] result;
    size_t index;
    foreach (tile; findByTenant(tenantId)) {
      if (tile.tenantId != tenantId || tile.catalogId != catalogId)
        continue;
      if (index++ >= offset && (limit == 0 || result.length < limit))
        result ~= tile;
    }
    return result;
  }

  void removeByCatalog(TenantId tenantId, CatalogId catalogId) {
    foreach (tile; findByCatalog(tenantId, catalogId, 0, 0))
      remove(tile);
  }

  Tile[] search(TenantId tenantId, string query, size_t offset = 0, size_t limit = 100) {
    if (!tenantId.isAssigned)
      return null;
    Tile[] result;
    auto lowerQuery = query.toLower();
    size_t index;
    foreach (tile; findByTenant(tenantId)) {
      if (tile.tenantId != tenantId)
        continue;
      bool matches = tile.title.toLower().indexOf(lowerQuery) >= 0
        || tile.description.toLower().indexOf(lowerQuery) >= 0;
      if (!matches)
        matches = tile.keywords.any!(kw => kw.toLower().indexOf(lowerQuery) >= 0);
      if (matches && index++ >= offset && (limit == 0 || result.length < limit))
        result ~= tile;
    }
    return result;
  }
}
