/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.catalogs;
// import neko.services.portal.domain.entities.catalog;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — catalog persistence.
interface ICatalogRepository : IRepository!(Catalog, CatalogId) {

  size_t countByProvider(ProviderId providerId);
  Catalog[] findByProvider(ProviderId providerId);
  void removeByProvider(ProviderId providerId);
  
}
