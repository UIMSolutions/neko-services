/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.domain.ports.repositories.pages;

// import neko.services.portal.domain.entities.page;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Port: outgoing — page persistence.
interface IPageRepository {
  bool existsById(PageId id);
  Page findById(PageId id);

  bool existsByAlias(SiteId siteId, string alias_);
  Page findByAlias(SiteId siteId, string alias_);

  Page[] findBySite(SiteId siteId, size_t offset = 0, size_t limit = 100);
  
  void save(Page page);
  void update(Page page);
  void remove(PageId id);
}
