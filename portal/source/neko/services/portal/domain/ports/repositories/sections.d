/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.sections;

// import neko.services.portal.domain.entities.section;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — section persistence.
interface ISectionRepository : ITenantRepository!(PortalSection, SectionId) {

  size_t countByPage(TenantId tenantId, PageId pageId);
  PortalSection[] findByPage(TenantId tenantId, PageId pageId);
  void removeByPage(TenantId tenantId, PageId pageId);
  
}
