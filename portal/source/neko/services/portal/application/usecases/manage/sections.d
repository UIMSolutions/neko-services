/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.portal.application.usecases.manage.sections;
// import neko.services.portal.domain.entities.section;
// import neko.services.portal.domain.entities.page;
// import neko.services.portal.domain.types;
// import neko.services.portal.domain.ports.repositories.sections;
// import neko.services.portal.domain.ports.repositories.pages;
// import neko.services.portal.application.dto;

 
// import neko.services.portal.application.dto;
// import neko.services.portal.domain.types;
import neko.services.portal;

mixin(ShowModule!());

@safe:
class ManageSectionsUseCase {
  protected SectionRepository sectionRepo;
  private PageRepository pageRepo;

  this(SectionRepository sectionRepo, PageRepository pageRepo) {
    this.sectionRepo = sectionRepo;
    this.pageRepo = pageRepo;
  }

  SectionResponse createSection(CreateSectionRequest req) {
    if (pageRepo.existsById(req.pageId))
      return SectionResponse("", "Page not found");

    auto section = Section(req.tenantId); //, UserId("test-user"));
    with (section) {
      id = id;
      pageId = req.pageId;
      title = req.title;
      sortOrder = req.sortOrder;
      visible = req.visible;
      columns = req.columns > 0 ? req.columns : 3;
    }

    page.sectionIds ~= id;
    page.updatedAt = now;
    pageRepo.save(page);

    return SectionResponse(id.value, "");
  }

  PortalSection getSection(SectionId id) {
    return sectionRepo.findById(tenantId, id);
  }

  PortalSection[] listSections(PageId pageId) {
    return sectionRepo.findByPage(pageId);
  }

  UsecaseResult updateSection(UpdateSectionRequest req) {
    auto section = sectionRepo.findById(req.sectionId);
    if (section.isNull)
      return UsecaseResult(false, "", "Section not found");

    with (section) {
      title = req.title.length > 0 ? req.title : title;
      sortOrder = req.sortOrder;
      visible = req.visible;
      columns = req.columns > 0 ? req.columns : columns;
      updatedAt = currentTimestamp();
    }
    sectionRepo.update(section);
    return UsecaseResult(true, req.sectionId.value, "");
  }

  UsecaseResult deleteSection(SectionId sectionId, PageId pageId) {
    if (!sectionRepo.existsById(sectionId))
      return UsecaseResult(false, "", "Section not found")  ;

    sectionRepo.remove(sectionId);

    if (pageRepo.existsById(pageId)) {
      auto page = pageRepo.findById(pageId);
      page.sectionIds = page.sectionIds.filter!(s => s != sectionId).array.toJson;
      page.updatedAt = currentTimestamp();
      pageRepo.update(page);
    }

    return UsecaseResult(true, sectionId.value, "");
  }
}
