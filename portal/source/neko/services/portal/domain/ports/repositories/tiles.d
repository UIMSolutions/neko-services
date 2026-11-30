/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.tiles;
// import neko.services.portal.domain.entities.tile;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — tile / app launcher persistence.
interface ITileRepository : TTenantRepository!(Tile, TileId) {

  size_t countByCatalog(CatalogId catalogId);
  Tile[] findByCatalog(CatalogId catalogId, size_t offset = 0, size_t limit = 100);
  void removeByCatalog(CatalogId catalogId);
  
  Tile[] search(TenantId tenantId, string query, size_t offset = 0, size_t limit = 100);

}
