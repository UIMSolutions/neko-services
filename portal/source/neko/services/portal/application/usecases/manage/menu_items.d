/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.application.usecases.manage.menu_items;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class ManageMenuItemsUseCase {
  protected IMenuItemRepository menuRepo;
  private ISiteRepository siteRepo;
  private IPageRepository pageRepo;

  this(IMenuItemRepository menuRepo, ISiteRepository siteRepo, IPageRepository pageRepo) {
    this.menuRepo = menuRepo;
    this.siteRepo = siteRepo;
    this.pageRepo = pageRepo;
  }

  private bool validParent(TenantId tenantId, SiteId siteId, MenuItemId parentId, MenuItemId self = MenuItemId.init) {
    MenuItemId[] visited;
    while (parentId.isAssigned) {
      if (parentId == self || visited.canFind(parentId))
        return false;
      visited ~= parentId;
      auto parent = getMenuItem(tenantId, parentId);
      if (parent.isNull || parent.siteId != siteId)
        return false;
      parentId = parent.parentId;
    }
    return true;
  }

  private bool validTarget(TenantId tenantId, SiteId siteId, PageId target) {
    if (!target.isAssigned)
      return true;
    auto page = pageRepo.findById(tenantId, target);
    return !page.isNull && page.tenantId == tenantId && page.siteId == siteId;
  }

  MenuItemResponse createMenuItem(CreateMenuItemRequest req) {
    if (req.title.length == 0)
      return MenuItemResponse(MenuItemId.init, "Menu item title is required");
    if (!req.tenantId.isAssigned || !req.siteId.isAssigned)
      return MenuItemResponse(MenuItemId.init, "Tenant and site ID are required");
    auto site = siteRepo.findById(req.tenantId, req.siteId);
    if (site.isNull || site.tenantId != req.tenantId)
      return MenuItemResponse(MenuItemId.init, "Site not found");
    if (!validParent(req.tenantId, req.siteId, req.parentId)
        || !validTarget(req.tenantId, req.siteId, req.targetPageId))
      return MenuItemResponse(MenuItemId.init, "Invalid parent or target page");
    if (req.allowedRoleIds.any!(role => role.length == 0))
      return MenuItemResponse(MenuItemId.init, "Invalid role ID");

    auto item = MenuItem(req.tenantId);
    item.siteId = site.id;
    item.title = req.title;
    item.icon = req.icon;
    item.parentId = req.parentId;
    item.targetPageId = req.targetPageId;
    item.targetUrl = req.targetUrl;
    item.navigationTarget = req.navigationTarget;
    item.allowedRoleIds = req.allowedRoleIds.map!(role => RoleId.fromValue(role)).array;
    item.sortOrder = req.sortOrder;
    item.visible = req.visible;

    menuRepo.save(item);
    site.menuItemIds = site.menuItemIds.dup ~ item.id;
    site.update();
    siteRepo.update(site);
    return MenuItemResponse(item.id, "");
  }

  MenuItem getMenuItem(TenantId tenantId, MenuItemId id) {
    if (!tenantId.isAssigned || !id.isAssigned)
      return MenuItem.init;
    auto item = menuRepo.findById(tenantId, id);
    return item.tenantId == tenantId ? item : MenuItem.init;
  }

  MenuItem[] listMenuItems(TenantId tenantId, SiteId siteId) {
    if (!tenantId.isAssigned || !siteId.isAssigned)
      return null;
    return menuRepo.findBySite(tenantId, siteId);
  }

  MenuItem[] getChildren(TenantId tenantId, MenuItemId parentId) {
    if (!tenantId.isAssigned || !parentId.isAssigned || getMenuItem(tenantId, parentId).isNull)
      return null;
    return menuRepo.findChildren(tenantId, parentId);
  }

  UsecaseResult updateMenuItem(TenantId tenantId, UpdateMenuItemRequest req) {
    auto item = getMenuItem(tenantId, req.menuItemId);
    if (item.isNull)
      return UsecaseResult(false, "", "Menu item not found");
    if (!validParent(tenantId, item.siteId, req.parentId, item.id)
        || !validTarget(tenantId, item.siteId, req.targetPageId))
      return UsecaseResult(false, "", "Invalid parent or target page");
    if (req.replaceAllowedRoles && req.allowedRoleIds.any!(role => role.length == 0))
      return UsecaseResult(false, "", "Invalid role ID");

    item.title = req.title.length > 0 ? req.title : item.title;
    item.icon = req.icon;
    item.parentId = req.parentId;
    item.targetPageId = req.targetPageId;
    item.targetUrl = req.targetUrl;
    item.navigationTarget = req.navigationTarget;
    if (req.replaceAllowedRoles)
      item.allowedRoleIds = req.allowedRoleIds.map!(role => RoleId.fromValue(role)).array;
    item.sortOrder = req.sortOrder;
    item.visible = req.visible;
    item.update();
    menuRepo.update(item);
    return UsecaseResult(true, item.id.value, "Menu item updated successfully.");
  }

  UsecaseResult deleteMenuItem(TenantId tenantId, MenuItemId id, SiteId expectedSite = SiteId.init) {
    auto item = getMenuItem(tenantId, id);
    if (item.isNull || (expectedSite.isAssigned && item.siteId != expectedSite))
      return UsecaseResult(false, "", "Menu item not found");
    if (menuRepo.countChildren(tenantId, id) > 0)
      return UsecaseResult(false, "", "Menu item has children");

    auto site = siteRepo.findById(tenantId, item.siteId);
    if (site.isNull || site.tenantId != tenantId)
      return UsecaseResult(false, "", "Site not found");
    menuRepo.removeById(tenantId, item.id);
    site.menuItemIds = site.menuItemIds.filter!(entry => entry != item.id).array;
    site.update();
    siteRepo.update(site);
    return UsecaseResult(true, item.id.value, "Menu item deleted successfully.");
  }
}

@safe unittest {
  auto sites = new SiteRepository();
  auto pages = new PageRepository();
  auto menus = new MenuItemRepository();
  auto useCase = new ManageMenuItemsUseCase(menus, sites, pages);
  auto a = TenantId.fromValue("tenant-a");
  auto b = TenantId.fromValue("tenant-b");
  auto siteId = SiteId.fromValue("0007");
  auto otherSite = SiteId.fromValue("0008");
  auto foreignPage = PageId.fromValue("0009");
  sites.save(Site(a, siteId));
  sites.save(Site(b, siteId));
  sites.save(Site(a, otherSite));
  auto page = Page(b, foreignPage);
  page.siteId = siteId;
  pages.save(page);

  CreateMenuItemRequest request;
  request.tenantId = a;
  request.siteId = siteId;
  request.title = "Root";
  request.allowedRoleIds = ["0004"];
  request.targetPageId = foreignPage;
  assert(!useCase.createMenuItem(request).isSuccess());
  request.targetPageId = PageId.init;
  auto root = useCase.createMenuItem(request);
  assert(root.isSuccess() && root.menuItemId.isAssigned);
  auto id = root.menuItemId;
  auto other = MenuItem(b, id);
  other.siteId = siteId;
  other.title = "Other tenant";
  menus.save(other);
  assert(useCase.listMenuItems(a, siteId).length == 1);
  assert(useCase.listMenuItems(b, siteId).length == 1);
  assert(sites.findById(a, siteId).menuItemIds == [id]);
  assert(sites.findById(b, siteId).menuItemIds.length == 0);
  request.title = "Child";
  request.parentId = id;
  request.siteId = otherSite;
  assert(!useCase.createMenuItem(request).isSuccess());
  request.siteId = siteId;
  auto child = useCase.createMenuItem(request);
  assert(child.isSuccess());
  assert(useCase.getChildren(a, id).length == 1);
  assert(useCase.getChildren(b, id).length == 0);
  assert(!useCase.deleteMenuItem(a, id).success);
  UpdateMenuItemRequest update;
  update.menuItemId = id;
  update.parentId = child.menuItemId;
  assert(!useCase.updateMenuItem(a, update).success);
  update.parentId = MenuItemId.init;
  update.title = "Changed";
  assert(!useCase.updateMenuItem(TenantId.init, update).success);
  assert(useCase.updateMenuItem(a, update).success);
  assert(useCase.getMenuItem(a, id).allowedRoleIds[0].value == "0004");
  assert(useCase.getMenuItem(b, id).title == "Other tenant");
  assert(useCase.deleteMenuItem(a, child.menuItemId).success);
  assert(!useCase.deleteMenuItem(a, id, otherSite).success);
  assert(useCase.deleteMenuItem(a, id).success);
  assert(sites.findById(a, siteId).menuItemIds.length == 0);
  assert(!useCase.getMenuItem(b, id).isNull);
}
