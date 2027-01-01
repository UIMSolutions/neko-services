/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// A software translation project: texts of one source language that are
/// translated into one or more target languages.
module uim.platform.translation.domain.entities.translation_project;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

struct TranslationProject {
  mixin TenantEntity!TranslationProjectId;
  string name; /// unique in the tenant
  string description;
  ProjectType projectType = ProjectType.api;
  string sourceLanguage = "en"; /// BCP-47 tag
  string[] targetLanguages; /// BCP-47 tags, e.g. ["de", "fr"]
  TranslationProvider provider = TranslationProvider.machineMt;
  string domainName; /// subject area, e.g. "FI" ("" = general)
  string repositoryUrl; /// git
  string baseBranch; /// git
  string abapSystemId; /// abap
  string companyMltrId; /// the company MLTR that is asked first, "" = none
  bool reviewRequired; /// translations have to be confirmed
  bool postEditingRequired; /// … after somebody edited them; includes the review
  bool escapeNonAscii; /// .properties files with \uXXXX
  string fileType; /// FileType that files must have, "" = any
  // progress, maintained by the translation runs
  ProjectStatus status = ProjectStatus.draft;
  long textCount;
  int completionPercent; /// translated (text, language) pairs of all pairs
  long lastTranslatedAt;

  bool isArchived() const {
    return status == ProjectStatus.archived;
  }

  /// Archived projects are read-only.
  void requireWritable() const {
    if (isArchived)
      throw TranslationException.conflict("rule.projectArchived", name);
  }

  void requireTarget(string language) const {
    if (!targetLanguages.canFind(language))
      throw TranslationException.ruleViolation("rule.languageNotInProject", language, name);
  }

  void validate() const {
    requireText(name, "name");
    requireMaxLength(name, 120, "name");
    requireMaxLength(description, 2000, "description");
    requireTargetLanguages(sourceLanguage, targetLanguages);
    requireDomain(domainName);
    if (fileType.length)
      parseDomainEnum!FileType(fileType, "fileType");
    if (projectType == ProjectType.git && !isRepositoryUrl(repositoryUrl))
      throw TranslationException.invalid("error.repositoryUrl", repositoryUrl);
    if (projectType == ProjectType.abap)
      requireText(abapSystemId, "abapSystemId");
  }
}

///
unittest {
  TranslationProject p;
  p.name = "Shop";
  p.targetLanguages = ["de", "fr"];
  p.validate();
  p.projectType = ProjectType.git;
  assert(failsWith(TranslationErrorKind.invalid, () { p.validate(); }));
  p.repositoryUrl = "https://github.com/acme/shop.git";
  p.validate();
  assert(failsWith(TranslationErrorKind.ruleViolation, () { p.requireTarget("es"); }));
  p.status = ProjectStatus.archived;
  assert(failsWith(TranslationErrorKind.conflict, () { p.requireWritable(); }));
}
