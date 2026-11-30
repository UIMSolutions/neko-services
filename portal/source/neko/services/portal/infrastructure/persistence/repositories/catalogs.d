/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.catalogs;
// import neko.services.portal.domain.entities.catalog;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.catalogs;

import neko.services.portal;

mixin(ShowModule!());

@safe:

class CatalogRepository : TenantRepository!(Catalog, CatalogId), ICatalogRepository {

  size_t countByProvider(ProviderId providerId) {
    return findByProvider(providerId).length;
  }

  Catalog[] filterByProvider(Catalog[] catalogs, ProviderId providerId) {
    return catalogs.filter!(c => c.providerId == providerId).array;
  }

  Catalog[] findByProvider(ProviderId providerId) {
    return findByTenant(tenantId).filter!(c => c.providerId == providerId).array;
  }

  void removeByProvider(ProviderId providerId) {
    findByProvider(providerId).each!(c => remove(c.id));
  }

}
