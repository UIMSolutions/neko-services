/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.infrastructure.container;
// import neko.services.portal.infrastructure.config;
// 
// Repositories
// import neko.services.portal.infrastructure.persistence.repositories.site;
// import neko.services.portal.infrastructure.persistence.repositories.page;
// import neko.services.portal.infrastructure.persistence.repositories.section;
// import neko.services.portal.infrastructure.persistence.repositories.tile;
// import neko.services.portal.infrastructure.persistence.repositories.catalog;
// import neko.services.portal.infrastructure.persistence.repositories.provider;
// import neko.services.portal.infrastructure.persistence.repositories.role;
// import neko.services.portal.infrastructure.persistence.repositories.theme;
// import neko.services.portal.infrastructure.persistence.repositories.menu_item;
// import neko.services.portal.infrastructure.persistence.repositories.translation;
// 
// Use Cases
// import neko.services.portal.application.usecases.manage.sites;
// import neko.services.portal.application.usecases.manage.pages;
// import neko.services.portal.application.usecases.manage.sections;
// import neko.services.portal.application.usecases.manage.tiles;
// import neko.services.portal.application.usecases.manage.catalogs;
// import neko.services.portal.application.usecases.manage.providers;
// import neko.services.portal.application.usecases.manage.roles;
// import neko.services.portal.application.usecases.manage.themes;
// import neko.services.portal.application.usecases.manage.menu_items;
// import neko.services.portal.application.usecases.manage.translations;
// 
// Controllers
// import neko.services.identity.authentication.presentation.http.site;
// import neko.services.identity.authentication.presentation.http.page;
// import neko.services.identity.authentication.presentation.http.section;
// import neko.services.identity.authentication.presentation.http.tile;
// import neko.services.identity.authentication.presentation.http.catalog;
// import neko.services.identity.authentication.presentation.http.provider;
// import neko.services.identity.authentication.presentation.http.role;
// import neko.services.identity.authentication.presentation.http.theme;
// import neko.services.identity.authentication.presentation.http.menu_item;
// import neko.services.identity.authentication.presentation.http.translation;
// import neko.services.identity.authentication.presentation.http.health;

    // import neko.services.portal.application.usecases.manage;


import neko.services.portal;

mixin(ShowModule!());

@safe:
/// Dependency injection container — wires all layers together.
struct Container {
  // Repositories (driven adapters)
  ISiteRepository siteRepo;
  IPageRepository pageRepo;
  ISectionRepository sectionRepo;
  ITileRepository tileRepo;
  ICatalogRepository catalogRepo;
  IProviderRepository providerRepo;
  IRoleRepository roleRepo;
  IThemeRepository themeRepo;
  IMenuItemRepository menuItemRepo;
  ITranslationRepository translationRepo;

  // Use cases (application layer)
  ManageSitesUseCase manageSites;
  ManagePagesUseCase managePages;
  ManageSectionsUseCase manageSections;
  ManageTilesUseCase manageTiles;
  ManageCatalogsUseCase manageCatalogs;
  ManageProvidersUseCase manageProviders;
  ManageRolesUseCase manageRoles;
  ManageThemesUseCase manageThemes;
  ManageMenuItemsUseCase manageMenuItems;
  ManageTranslationsUseCase manageTranslations;

  // Controllers (driving adapters)
  SiteController siteController;
  PageController pageController;
  SectionController sectionController;
  TileController tileController;
  CatalogController catalogController;
  ProviderController providerController;
  RoleController roleController;
  ThemeController themeController;
  MenuItemController menuItemController;
  TranslationController translationController;
  HealthController healthController;
}
/// Build the full dependency graph.
Container buildContainer(SrvConfig config) {
  Container c;

  // Infrastructure adapters
  c.siteRepo = new SiteRepository();
  c.pageRepo = new PageRepository();
  c.sectionRepo = new SectionRepository();
  c.tileRepo = new TileRepository();
  c.catalogRepo = new CatalogRepository();
  c.providerRepo = new ProviderRepository();
  c.roleRepo = new RoleRepository();
  c.themeRepo = new ThemeRepository();
  c.menuItemRepo = new MenuItemRepository();
  c.translationRepo = new TranslationRepository();

  // Application use cases
  c.manageSites = new ManageSitesUseCase(c.siteRepo);
  c.managePages = new ManagePagesUseCase(c.pageRepo, c.siteRepo);
  c.manageSections = new ManageSectionsUseCase(c.sectionRepo, c.pageRepo);
  c.manageTiles = new ManageTilesUseCase(c.tileRepo);
  c.manageCatalogs = new ManageCatalogsUseCase(c.catalogRepo);
  c.manageProviders = new ManageProvidersUseCase(c.providerRepo);
  c.manageRoles = new ManageRolesUseCase(c.roleRepo);
  c.manageThemes = new ManageThemesUseCase(c.themeRepo);
  c.manageMenuItems = new ManageMenuItemsUseCase(c.menuItemRepo, c.siteRepo, c.pageRepo);
  c.manageTranslations = new ManageTranslationsUseCase(c.translationRepo);

  // Presentation controllers
  c.siteController = new SiteController(c.manageSites);
  c.pageController = new PageController(c.managePages);
  c.sectionController = new SectionController(c.manageSections);
  c.tileController = new TileController(c.manageTiles);
  c.catalogController = new CatalogController(c.manageCatalogs);
  c.providerController = new ProviderController(c.manageProviders);
  c.roleController = new RoleController(c.manageRoles);
  c.themeController = new ThemeController(c.manageThemes);
  c.menuItemController = new MenuItemController(c.manageMenuItems);
  c.translationController = new TranslationController(c.manageTranslations);
  c.healthController = new HealthController("portal");

  return c;
}
