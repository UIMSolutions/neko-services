/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driven ports of the translation resources.
module uim.platform.translation.ports.repositories.translations;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

interface ITranslationProjectRepository : IEntityRepository!(TranslationProject, TranslationProjectId) {
  /// TranslationProject.init if there is none.
  TranslationProject findByName(TenantId t, string name);
}

interface IProjectTextRepository : IEntityRepository!(ProjectText, ProjectTextId) {
  ProjectText[] findByProject(TenantId t, TranslationProjectId project);
}

interface IGlossaryRepository : IEntityRepository!(GlossaryEntry, GlossaryEntryId) {
  /// By primary languages: entries for "de" also apply to "de-AT".
  GlossaryEntry[] findByLanguagePair(TenantId t, string sourceLanguage, string targetLanguage);
}

interface IProjectFileRepository : IEntityRepository!(ProjectFile, ProjectFileId) {
  ProjectFile[] findByProject(TenantId t, TranslationProjectId project);
}

interface IMltrFileRepository : IEntityRepository!(MltrFile, MltrFileId) {
  MltrFile[] findByMltr(TenantId t, CompanyMltrId mltr);
}

interface ITranslationJobRepository : IEntityRepository!(TranslationJob, TranslationJobId) {
  /// Oldest first.
  TranslationJob[] findByStatus(TenantId t, JobStatus status);
  TranslationJob[] findByProject(TenantId t, TranslationProjectId project);
}
