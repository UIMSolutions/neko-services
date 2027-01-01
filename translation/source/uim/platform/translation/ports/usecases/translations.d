/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving ports of the translation: projects, texts, glossary, jobs and the
/// translation without storing anything. Reading needs the scope Read,
/// everything else Write.
module uim.platform.translation.ports.usecases.translations;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

interface IManageProjects : IManageResource!(TranslationProject, TranslationProjectId, ProjectInput) {
  TranslationProject activate(TenantId t, TranslationProjectId id, const Caller caller);
  /// Archived projects are read-only.
  TranslationProject archive(TenantId t, TranslationProjectId id, const Caller caller);
  TranslationProject reopen(TenantId t, TranslationProjectId id, const Caller caller);
  /// Translate the missing texts; force replaces existing translations that
  /// were not reviewed.
  TranslationProject translate(TenantId t, TranslationProjectId id, bool force, const Caller caller);
  /// By id or unique name; throws notFound.
  TranslationProject resolve(TenantId t, string idOrName, const Caller caller);
  /// The next free id for programs that expect numbers.
  string nextNumber(TenantId t, const Caller caller);
}

interface IManageProjectTexts : IManageResource!(ProjectText, ProjectTextId, ProjectTextInput) {
  ProjectText[] byProject(TenantId t, TranslationProjectId project, const Caller caller);
  /// Translate into every target language again; reviewed translations stay.
  ProjectText translate(TenantId t, ProjectTextId id, const Caller caller);
  /// A translation written by a person: it counts as reviewed.
  ProjectText setTranslation(TenantId t, ProjectTextId id, string language, string text, const Caller caller);
  /// Store translations as they are (import).
  ProjectText putTranslations(TenantId t, ProjectTextId id, const TextTranslation[] translations, const Caller caller);
  /// Confirm the translation into a language ("" = all).
  ProjectText review(TenantId t, ProjectTextId id, string language, const Caller caller);
  /// The post-editing of a language ("" = all) is finished; the review can start.
  ProjectText finishPostEditing(TenantId t, ProjectTextId id, string language, const Caller caller);
  /// Back to the post-editing.
  ProjectText sendBack(TenantId t, ProjectTextId id, string language, const Caller caller);
  /// Many changes in one piece: the progress of the projects is computed once, at the end.
  void bulk(scope void delegate() @safe work);
}

interface IManageGlossary : IManageResource!(GlossaryEntry, GlossaryEntryId, GlossaryEntryInput) {
}

interface IManageJobs : IManageResource!(TranslationJob, TranslationJobId, JobInput) {
  /// Run one pending job now. Its failure is a result (status failed), not an exception.
  TranslationJob process(TenantId t, TranslationJobId id, const Caller caller);
  /// Run the pending jobs of a tenant, oldest first (limit 0 = all).
  JobRunReport processPending(TenantId t, size_t limit, const Caller caller);
  TranslationJob cancel(TenantId t, TranslationJobId id, const Caller caller);
  TranslationJob retry(TenantId t, TranslationJobId id, const Caller caller);
}

interface ITranslate {
  TranslateTextsResult translateTexts(TranslateTextsRequest r);
  /// Without a source language it is recognized.
  DocumentTranslationResult translateDocument(TranslateDocumentRequest r);
}
