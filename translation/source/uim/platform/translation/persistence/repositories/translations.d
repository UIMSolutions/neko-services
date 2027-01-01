/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Repositories of the translation resources.
module uim.platform.translation.persistence.repositories.translations;

import uim.platform.translation.application.dtos;
import uim.platform.translation.domain;
import uim.platform.translation.persistence;
import uim.platform.translation.ports;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

class TranslationProjectRepository : GenericRepository!(TranslationProject, TranslationProjectId), ITranslationProjectRepository {
  this(IDocumentStore store) {
    super(store, Collections.projects);
  }

  TranslationProject findByName(TenantId t, string name) {
    auto found = whereField(t, "name", name);
    return found.length ? found[0] : TranslationProject.init;
  }
}

class ProjectTextRepository : GenericRepository!(ProjectText, ProjectTextId), IProjectTextRepository {
  this(IDocumentStore store) {
    super(store, Collections.texts);
  }

  ProjectText[] findByProject(TenantId t, TranslationProjectId project) {
    return whereField(t, "projectId", project.value);
  }
}

class GlossaryRepository : GenericRepository!(GlossaryEntry, GlossaryEntryId), IGlossaryRepository {
  this(IDocumentStore store) {
    super(store, Collections.glossary);
  }

  GlossaryEntry[] findByLanguagePair(TenantId t, string sourceLanguage, string targetLanguage) {
    auto source = primaryLanguage(sourceLanguage), target = primaryLanguage(targetLanguage);
    return where(t, (const GlossaryEntry e) => primaryLanguage(e.sourceLanguage) == source && primaryLanguage(e.targetLanguage) == target);
  }
}

class ProjectFileRepository : GenericRepository!(ProjectFile, ProjectFileId), IProjectFileRepository {
  this(IDocumentStore store) {
    super(store, Collections.files);
  }

  ProjectFile[] findByProject(TenantId t, TranslationProjectId project) {
    return whereField(t, "projectId", project.value);
  }
}

class MltrFileRepository : GenericRepository!(MltrFile, MltrFileId), IMltrFileRepository {
  this(IDocumentStore store) {
    super(store, Collections.mltrFiles);
  }

  MltrFile[] findByMltr(TenantId t, CompanyMltrId mltr) {
    return whereField(t, "mltrId", mltr.value);
  }
}

class TranslationJobRepository : GenericRepository!(TranslationJob, TranslationJobId), ITranslationJobRepository {
  this(IDocumentStore store) {
    super(store, Collections.jobs);
  }

  TranslationJob[] findByStatus(TenantId t, JobStatus status) {
    return whereField(t, "status", status);
  }

  TranslationJob[] findByProject(TenantId t, TranslationProjectId project) {
    return whereField(t, "projectId", project.value);
  }
}
