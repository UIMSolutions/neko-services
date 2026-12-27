/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.pages;

import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Outgoing port for tenant-scoped page persistence.
interface IPageRepository : ITenantRepository!(Page, PageId) {
  bool existsByAlias(TenantId tenantId, SiteId siteId, string alias_);
  Page findByAlias(TenantId tenantId, SiteId siteId, string alias_);
  Page[] findBySite(TenantId tenantId, SiteId siteId, size_t offset = 0, size_t limit = 100);
}
