/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.application.usecases.manage.catalogs;
// import neko.services.portal.domain.entities.catalog;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.catalogs;
// import neko.services.portal.application.dto;

// import neko.services.portal.application.dto;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
class ManageCatalogsUseCase {
  protected CatalogRepository catalogRepo;

  this(CatalogRepository catalogRepo) {
    this.catalogRepo = catalogRepo;
  }

  CatalogResponse createCatalog(CreateCatalogRequest req) {
    if (req.title.length == 0)
      return CatalogResponse(CatalogId(""), "Catalog title is required");

    auto catalog = Catalog(req.tenantId); //, UserId("test-user"));
    with (catalog) {
      title = req.title;
      description = req.description;
      providerId = req.providerId;
      tileIds = [];
      allowedRoleIds = req.allowedRoleIds.map!(r => RoleId(r)).array.toJson;
      active = req.active;
    }
    catalogRepo.save(catalog);
    return CatalogResponse(catalog.catalogId, "");
  }

  Catalog getCatalog(TenantId tenantId, CatalogId id) {
    return catalogRepo.findById(tenantId, id);
  }

  Catalog[] listCatalogs(TenantId tenantId, size_t offset = 0, size_t limit = 100) {
    return catalogRepo.findByTenant(tenantId, offset, limit);
  }

  UsecaseResult updateCatalog(UpdateCatalogRequest req) {
    if (!catalogRepo.existsById(req.tenantId, req.catalogId))
      return UsecaseResult(false, "", "Catalog not found");

    auto catalog = catalogRepo.findById(req.tenantId, req.catalogId);
    with (catalog) {
      title = req.title.length > 0 ? req.title : catalog.title;
      description = req.description;
      allowedRoleIds = req.allowedRoleIds.map!(r => RoleId(r)).array.toJson;
      active = req.active;
      updatedAt = currentTimestamp();
    }
    
    catalogRepo.update(catalog);
    return UsecaseResult(true, catalog.catalogId.value, "Catalog updated successfully.");
  }

  UsecaseResult deleteCatalog(TenantId tenantId, CatalogId id) {
    auto catalog = catalogRepo.findById(tenantId, id);
    if (catalog.isNull)
      return UsecaseResult(false, "", "Catalog not found");

    catalogRepo.remove(catalog);
    return UsecaseResult(true, id.value, "Catalog deleted successfully.");
  }
}
