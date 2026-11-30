/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.application.usecases.manage.menu_items;
// import neko.services.portal.domain.entities.menu_item;
// import neko.services.portal.domain.entities.site;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.menu_items;
// import neko.services.portal.domain.ports.repositories.sites;
// import neko.services.portal.application.dto;

 
// import neko.services.portal.application.dto;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
class ManageMenuItemsUseCase {
  protected MenuItemRepository menuRepo;
  private SiteRepository siteRepo;

  this(MenuItemRepository menuRepo, SiteRepository siteRepo) {
    this.menuRepo = menuRepo;
    this.siteRepo = siteRepo;
  }

  MenuItemResponse createMenuItem(CreateMenuItemRequest req) {
    if (req.title.length == 0)
      return MenuItemResponse(MenuItemId(""), "Menu item title is required");

    if (!siteRepo.existsById(req.siteId))
      return MenuItemResponse(MenuItemId(""), "Site not found");

    auto item = MenuItem(req.tenantId); //, UserId("test-user"));
    with (item) {
      siteId = req.siteId;
      title = req.title;
      icon = req.icon;
      parentId = req.parentId;
      targetPageId = req.targetPageId;
      targetUrl = req.targetUrl;
      navigationTarget = req.navigationTarget;
      allowedRoleIds = req.allowedRoleIds.map!(r => RoleId(r)).array.toJson;
      sortOrder = req.sortOrder;
      visible = req.visible;
    }
    menuRepo.save(item);

    if (siteRepo.existsById(req.siteId)) {
      auto site = siteRepo.findById(req.siteId);
      site.menuItemIds ~= item.menuItemId;
      site.updatedAt = currentTimestamp();
      siteRepo.update(site);
    }

    return MenuItemResponse(item.menuItemId, "");
  }

  MenuItem getMenuItem(MenuItemId id) {
    return menuRepo.findById(tenantId, id);
  }

  MenuItem[] listMenuItems(SiteId siteId) {
    return menuRepo.findBySite(siteId);
  }

  MenuItem[] getChildren(MenuItemId parentId) {
    return menuRepo.findChildren(parentId);
  }

  UsecaseResult updateMenuItem(UpdateMenuItemRequest req) {
    if (!menuRepo.existsById(req.menuItemId))
      return UsecaseResult(false, "", "Menu item not found");

    auto item = menuRepo.findById(req.menuItemId);
    with (item) {
      title = req.title.length > 0 ? req.title : item.title;
      icon = req.icon;
      parentId = req.parentId;
      targetPageId = req.targetPageId;
      targetUrl = req.targetUrl;
      navigationTarget = req.navigationTarget;
      allowedRoleIds = req.allowedRoleIds.map!(r => RoleId(r)).array.toJson;
      sortOrder = req.sortOrder;
      visible = req.visible;
      updatedAt = currentTimestamp();
    }
    menuRepo.update(item);
    return UsecaseResult(true, item.menuItemId.value, "Menu item updated successfully.");
  }

  UsecaseResult deleteMenuItem(MenuItemId menuItemId, SiteId siteId) {
    if (!menuRepo.existsById(menuItemId))
      return UsecaseResult(false, "", "Menu item not found");

    menuRepo.remove(menuItemId);

    if (siteRepo.existsById(siteId)) {
      auto site = siteRepo.findById(siteId);
      site.menuItemIds = site.menuItemIds.filter!(m => m != menuItemId).array.toJson;
      site.updatedAt = currentTimestamp();
      siteRepo.update(site);
    }

    return UsecaseResult(true, menuItemId.value, "Menu item deleted successfully.");
  }
}
