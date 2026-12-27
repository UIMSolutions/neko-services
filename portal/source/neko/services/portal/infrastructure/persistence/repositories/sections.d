/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.sections;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class SectionRepository : TenantRepository!(PortalSection, SectionId), ISectionRepository {
  size_t countByPage(TenantId tenantId, PageId pageId) {
    return findByPage(tenantId, pageId).length;
  }

  PortalSection[] findByPage(TenantId tenantId, PageId pageId) {
    if (!tenantId.isAssigned || !pageId.isAssigned)
      return null;
    return findByTenant(tenantId)
      .filter!(section => section.tenantId == tenantId && section.pageId == pageId).array;
  }

  void removeByPage(TenantId tenantId, PageId pageId) {
    foreach (section; findByPage(tenantId, pageId))
      remove(section);
  }
}
