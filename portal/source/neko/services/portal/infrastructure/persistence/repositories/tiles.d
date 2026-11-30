/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.tiles;
// import neko.services.portal.domain.entities.tile;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.tiles;
// import std.string : toLower, indexOf;
import neko.services.portal;

mixin(ShowModule!());

@safe:
class TileRepository : TenantRepository!(Tile, TileId), ITileRepository {

  // #region ByCatalog
  size_t countByCatalog(TenantId tenantId, CatalogId catalogId) {
    return findByCatalog(tenantId, catalogId).length;
  }

  Tile[] filterByCatalog(Tile[] tiles, CatalogId catalogId) {
    return tiles.filter!(t => t.catalogId == catalogId).array;
  }

  Tile[] findByCatalog(TenantId tenantId, CatalogId catalogId) {
    return filterByCatalog(findByTenant(tenantId), catalogId);
  }

  void removeByCatalog(TenantId tenantId, CatalogId catalogId) {
    findByCatalog(tenantId, catalogId).each!(t => remove(t));
  }
  // #endregion ByCatalog

  Tile[] search(TenantId tenantId, string query, size_t offset = 0, size_t limit = 100) {
    Tile[] result;
    auto lowerQuery = query.toLower();
    size_t idx;
    foreach (t; findByTenant(tenantId))
      if (t.tenantId != tenantId)
        continue;

    bool matches = t.title.toLower().indexOf(lowerQuery) >= 0
      || t.description.toLower().indexOf(lowerQuery) >= 0;

    if (!matches) {
      foreach (kw; t.keywords) {
        if (kw.toLower().indexOf(lowerQuery) >= 0) {
          matches = true;
          break;
        }
      }
    }

    if (matches) {
      if (idx >= offset && result.length < limit)
        result ~= t;
      idx++;
    }

    return result;
  }
}
