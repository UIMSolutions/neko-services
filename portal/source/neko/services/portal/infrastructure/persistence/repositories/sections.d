/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.sections;
// import neko.services.portal.domain.entities.section;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.sections;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class SectionRepository : SectionRepository {
  protected PortalSection[SectionId] store;

  bool existsById(SectionId id) {
    return id in store ? true : false;
  }

  PortalSection findById(SectionId id) {
    return existsById(id) ? store[id] : PortalSection.init;
  }

  PortalSection[] findByPage(PageId pageId) {
    return findByTenant(tenantId).filter!(s => s.pageId == pageId).array;
  }

  void save(PortalSection section) {
    store[section.id] = section;
  }

  void update(PortalSection section) {
    store[section.id] = section;
  }

  void remove(SectionId id) {
    removeById(id);
  }
}
