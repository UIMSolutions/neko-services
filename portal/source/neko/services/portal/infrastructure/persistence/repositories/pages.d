/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.pages;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class PageRepository : TenantRepository!(Page, PageId), IPageRepository {
  bool existsByAlias(TenantId tenantId, SiteId siteId, string alias_) {
    return !findByAlias(tenantId, siteId, alias_).isNull;
  }

  Page findByAlias(TenantId tenantId, SiteId siteId, string alias_) {
    if (!tenantId.isAssigned || !siteId.isAssigned)
      return Page.init;
    foreach (page; findByTenant(tenantId))
      if (page.tenantId == tenantId && page.siteId == siteId && page.alias_ == alias_)
        return page;
    return Page.init;
  }

  Page[] findBySite(TenantId tenantId, SiteId siteId, size_t offset = 0, size_t limit = 100) {
    if (!tenantId.isAssigned || !siteId.isAssigned)
      return null;
    Page[] result;
    size_t index;
    foreach (page; findByTenant(tenantId)) {
      if (page.tenantId != tenantId || page.siteId != siteId)
        continue;
      if (index++ >= offset && (limit == 0 || result.length < limit))
        result ~= page;
    }
    return result;
  }
}
