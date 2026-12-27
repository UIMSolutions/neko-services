/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.persistence.repositories.menu_items;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class MenuItemRepository : TenantRepository!(MenuItem, MenuItemId), IMenuItemRepository {
  bool existsByName(TenantId tenantId, SiteId siteId, string name) {
    return !findByName(tenantId, siteId, name).isNull;
  }

  MenuItem findByName(TenantId tenantId, SiteId siteId, string name) {
    foreach (item; findBySite(tenantId, siteId))
      if (item.title == name)
        return item;
    return MenuItem.init;
  }

  void removeByName(TenantId tenantId, SiteId siteId, string name) {
    auto item = findByName(tenantId, siteId, name);
    if (!item.isNull)
      remove(item);
  }

  size_t countBySite(TenantId tenantId, SiteId siteId) {
    return findBySite(tenantId, siteId).length;
  }

  MenuItem[] findBySite(TenantId tenantId, SiteId siteId) {
    if (!tenantId.isAssigned || !siteId.isAssigned)
      return null;
    return findByTenant(tenantId)
      .filter!(item => item.tenantId == tenantId && item.siteId == siteId).array;
  }

  void removeBySite(TenantId tenantId, SiteId siteId) {
    foreach (item; findBySite(tenantId, siteId))
      remove(item);
  }

  size_t countChildren(TenantId tenantId, MenuItemId parentId) {
    return findChildren(tenantId, parentId).length;
  }

  MenuItem[] findChildren(TenantId tenantId, MenuItemId parentId) {
    if (!tenantId.isAssigned)
      return null;
    return findByTenant(tenantId)
      .filter!(item => item.tenantId == tenantId && item.parentId == parentId).array;
  }

  void removeChildren(TenantId tenantId, MenuItemId parentId) {
    // An unassigned parent selects roots, which must not be bulk-deleted here.
    if (!parentId.isAssigned)
      return;
    foreach (item; findChildren(tenantId, parentId))
      remove(item);
  }
}
