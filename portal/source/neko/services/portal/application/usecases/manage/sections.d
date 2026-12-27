/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.application.usecases.manage.sections;

import neko.services.portal;

mixin(ShowModule!());

@safe:
class ManageSectionsUseCase {
  protected ISectionRepository sectionRepo;
  private IPageRepository pageRepo;

  this(ISectionRepository sectionRepo, IPageRepository pageRepo) {
    this.sectionRepo = sectionRepo;
    this.pageRepo = pageRepo;
  }

  SectionResponse createSection(CreateSectionRequest req) {
    if (!req.tenantId.isAssigned || !req.pageId.isAssigned)
      return SectionResponse(SectionId.init, "Tenant and page ID are required");
    auto page = pageRepo.findById(req.tenantId, req.pageId);
    if (page.isNull || page.tenantId != req.tenantId)
      return SectionResponse(SectionId.init, "Page not found");

    auto section = PortalSection(req.tenantId);
    section.pageId = page.id;
    section.title = req.title;
    section.sortOrder = req.sortOrder;
    section.visible = req.visible;
    section.columns = req.columns > 0 ? req.columns : 3;

    sectionRepo.save(section);
    page.sectionIds = page.sectionIds.dup ~ section.id;
    page.update();
    pageRepo.update(page);
    return SectionResponse(section.id, "");
  }

  PortalSection getSection(TenantId tenantId, SectionId id) {
    if (!tenantId.isAssigned || !id.isAssigned)
      return PortalSection.init;
    auto section = sectionRepo.findById(tenantId, id);
    return section.tenantId == tenantId ? section : PortalSection.init;
  }

  PortalSection[] listSections(TenantId tenantId, PageId pageId) {
    if (!tenantId.isAssigned || !pageId.isAssigned)
      return null;
    return sectionRepo.findByPage(tenantId, pageId);
  }

  UsecaseResult updateSection(TenantId tenantId, UpdateSectionRequest req) {
    auto section = getSection(tenantId, req.sectionId);
    if (section.isNull)
      return UsecaseResult(false, "", "Section not found");

    section.title = req.title.length > 0 ? req.title : section.title;
    section.sortOrder = req.sortOrder;
    section.visible = req.visible;
    section.columns = req.columns > 0 ? req.columns : section.columns;
    section.update();
    sectionRepo.update(section);
    return UsecaseResult(true, section.id.value, "");
  }

  UsecaseResult deleteSection(TenantId tenantId, SectionId sectionId, PageId expectedPage = PageId.init) {
    auto section = getSection(tenantId, sectionId);
    if (section.isNull || (expectedPage.isAssigned && section.pageId != expectedPage))
      return UsecaseResult(false, "", "Section not found");

    // Parent is taken from the stored section, never from an unchecked request.
    auto page = pageRepo.findById(tenantId, section.pageId);
    if (page.isNull || page.tenantId != tenantId)
      return UsecaseResult(false, "", "Page not found");

    sectionRepo.removeById(tenantId, section.id);
    page.sectionIds = page.sectionIds.filter!(id => id != section.id).array;
    page.update();
    pageRepo.update(page);
    return UsecaseResult(true, section.id.value, "");
  }
}

@safe unittest {
  auto pages = new PageRepository();
  auto sections = new SectionRepository();
  auto useCase = new ManageSectionsUseCase(sections, pages);
  auto a = TenantId.fromValue("tenant-a");
  auto b = TenantId.fromValue("tenant-b");
  auto pageId = PageId.fromValue("0007");
  auto otherPageId = PageId.fromValue("0008");
  pages.save(Page(a, pageId));
  pages.save(Page(b, pageId));
  pages.save(Page(a, otherPageId));

  CreateSectionRequest req;
  req.tenantId = a;
  req.pageId = pageId;
  req.title = "Section";
  auto created = useCase.createSection(req);
  assert(created.isSuccess() && created.sectionId.isAssigned);
  auto id = created.sectionId;
  assert(pages.findById(a, pageId).sectionIds == [id]);
  assert(pages.findById(b, pageId).sectionIds.length == 0);
  assert(useCase.getSection(b, id).isNull);
  auto other = PortalSection(b, id);
  other.pageId = pageId;
  other.title = "Other tenant";
  sections.save(other);
  assert(useCase.listSections(a, pageId).length == 1);
  assert(useCase.listSections(b, pageId).length == 1);
  UpdateSectionRequest update;
  update.sectionId = id;
  update.title = "Changed";
  assert(!useCase.updateSection(TenantId.init, update).success);
  assert(useCase.updateSection(a, update).success);
  assert(useCase.getSection(b, id).title == "Other tenant");
  assert(!useCase.deleteSection(a, id, otherPageId).success);
  assert(useCase.getSection(a, id).title == "Changed");
  assert(useCase.deleteSection(a, id).success);
  assert(pages.findById(a, pageId).sectionIds.length == 0);
  assert(!useCase.getSection(b, id).isNull);
  req.tenantId = b;
  req.pageId = otherPageId;
  assert(!useCase.createSection(req).isSuccess());
}
