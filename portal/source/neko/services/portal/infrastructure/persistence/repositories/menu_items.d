/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.menu_items;
// import neko.services.portal.domain.entities.menu_item;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.menu_items;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class MenuItemRepository : MenuItemRepository {
  protected MenuItem[MenuItemId] store;

  bool existsById(MenuItemId id) {
    return (id in store) ? true : false;
  }

  MenuItem findById(MenuItemId id) {
    return existsById(id) ? store[id] : MenuItem.init;
  }

  MenuItem[] findBySite(SiteId siteId) {
    return findByTenant(tenantId).filter!(m => m.siteId == siteId).array;
  }

  MenuItem[] findChildren(MenuItemId parentId) {
    return findByTenant(tenantId).filter!(m => m.parentId == parentId).array;
  }

  void save(MenuItem item) {
    store[item.id] = item;
  }

  void update(MenuItem item) {
    store[item.id] = item;
  }

  void remove(MenuItemId id) {
    removeById(id);
  }
}
