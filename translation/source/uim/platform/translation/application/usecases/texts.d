/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Source texts of the projects. Keys are unique in the project; a changed
/// source text discards its translations.
module uim.platform.translation.application.usecases.texts;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageProjectTextsUseCase : ResourceInteractor!(ProjectText, ProjectTextId, ProjectTextInput), IManageProjectTexts {
  protected IManageProjects projects;
  protected ProjectTranslationService service;
  private size_t bulkDepth;
  private bool[string][string] bulkKeys; /// tenant/project → its keys, during bulk()

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    IManageProjects projects, ProjectTranslationService service) {
    super(repos, clock, audit, unitOfWork, policy);
    this.projects = projects;
    this.service = service;
  }

  protected override IEntityRepository!(ProjectText, ProjectTextId) store() {
    return repos.texts;
  }

  protected override string term() {
    return "text";
  }

  protected override string eventPrefix() {
    return "text";
  }

  protected override string requiredScope() {
    return writeScope;
  }

  /// The key is the identity in the translated program.
  protected override string[] immutableAttributes() {
    return ["projectId", "name"];
  }

  protected override ProjectTextInput toInput(const ProjectText e) {
    return ProjectTextInput(e.projectId.value, e.name, e.sourceText, e.textType, e.maxLength, e.context);
  }

  protected override void fromInput(TenantId t, ref ProjectText e, ProjectTextInput i, bool creating, const Caller caller) {
    requireText(i.projectId, "project");
    auto project = projects.resolve(t, creating ? i.projectId : e.projectId.value, caller);
    project.requireWritable();
    if (e.sourceText != i.sourceText)
      e.translations = null; // outdated
    e.projectId = project.id;
    e.name = i.name.strip;
    e.sourceText = i.sourceText;
    e.textType = parseDomainEnumOr!TextType(i.textType, TextType.uiText, "textType");
    e.maxLength = i.maxLength;
    e.context = i.context.strip;
    e.status = textStatusOf(e.translations, project.targetLanguages);
  }

  private ref bool[string] keysOf(TenantId t, TranslationProjectId project) return {
    auto at = t.value ~ "/" ~ project.value;
    if (at !in bulkKeys) {
      bool[string] keys;
      foreach (x; repos.texts.findByProject(t, project).filter!(x => x.fileId.isNull))
        keys[x.name] = true;
      bulkKeys[at] = keys;
    }
    return bulkKeys[at];
  }

  protected override void beforeSave(TenantId t, ref ProjectText e, bool creating, const string[] changed, const Caller caller) {
    if (!creating)
      return;
    if (bulkDepth ? (e.name in keysOf(t, e.projectId)) !is null : repos.texts.findByProject(t, e.projectId).any!(x => x.name == e.name && x.fileId == e.fileId))
      throw TranslationException.exists("text", e.name);
    auto limit = tenantQuotaOf(t).texts;
    if (TenantQuota.exceeded(limit, repos.texts.countAll(t)))
      throw TranslationException.ruleViolation("rule.quotaTexts", t.value, limit.to!string);
  }

  protected override void afterCreate(TenantId t, ref ProjectText e, const Caller caller) {
    if (bulkDepth)
      keysOf(t, e.projectId)[e.name] = true;
    service.refresh(t, e.projectId);
  }

  override ProjectText update(UpdateCommand!ProjectTextInput c) {
    auto e = super.update(c);
    service.refresh(c.tenantId, e.projectId);
    return e;
  }

  override void remove(TenantId t, ProjectTextId id, const Caller caller) {
    caller.require(writeScope);
    auto e = get(t, id, caller);
    auto project = repos.projects.findById(t, e.projectId);
    project.requireWritable();
    super.remove(t, id, caller);
    if (bulkDepth)
      keysOf(t, e.projectId).remove(e.name);
    service.refresh(t, e.projectId);
  }

  ProjectText[] byProject(TenantId t, TranslationProjectId project, const Caller caller) {
    return repos.texts.findByProject(t, project);
  }

  void bulk(scope void delegate() @safe work) {
    batch(() {
      bulkDepth++;
      scope (exit)
        if (--bulkDepth == 0)
          bulkKeys = null;
      service.bulk(work);
    });
  }

  // ── translations ───────────────────────────────────────────────────────

  /// Text and project for a change of the translations.
  private ProjectText writable(TenantId t, ProjectTextId id, const Caller caller, out TranslationProject project) {
    caller.require(writeScope);
    auto e = get(t, id, caller);
    project = required(repos.projects.findById(t, e.projectId), "project", e.projectId.value);
    project.requireWritable();
    return e;
  }

  private ProjectText store(ProjectText e, const TranslationProject project, const Caller caller, string event, string languages) {
    e.status = textStatusOf(e.translations, project.targetLanguages);
    stampUpdated(e, caller.user, now);
    batch(() {
      repos.texts.save(e);
      service.refresh(e.tenantId, project.id);
    });
    auto data = auditData(e);
    data["languages"] = languages;
    emit(event, e.tenantId, caller.user, e.id.value, data);
    return e;
  }

  ProjectText translate(TenantId t, ProjectTextId id, const Caller caller) {
    TranslationProject project;
    auto e = writable(t, id, caller, project);
    service.translate(project, [e], project.targetLanguages, true, caller.user);
    e = repos.texts.findById(t, id);
    emit("text.translated", t, caller.user, id.value, auditData(e));
    return e;
  }

  ProjectText setTranslation(TenantId t, ProjectTextId id, string language, string text, const Caller caller) {
    TranslationProject project;
    auto e = writable(t, id, caller, project);
    auto lang = normalizeLanguage(language);
    requireLanguage(lang, "targetLanguage");
    project.requireTarget(lang);
    requireText(text, "translation");
    requireMaxLength(text, 4 * maxSourceTextLength, "translation");
    auto existing = translationFor(e.translations, lang);
    e.translations = withTranslation(e.translations, TextTranslation(lang, text,
        existing.text.length ? existing.provider : TranslationProvider.companyMltr, 100, 0,
        !project.reviewRequired && !project.postEditingRequired, now)); // a demanded review starts again
    return store(e, project, caller, "text.translated", lang);
  }

  ProjectText putTranslations(TenantId t, ProjectTextId id, const TextTranslation[] translations, const Caller caller) {
    TranslationProject project;
    auto e = writable(t, id, caller, project);
    foreach (x; translations) {
      TextTranslation n = x;
      n.language = normalizeLanguage(x.language);
      project.requireTarget(n.language);
      requireText(n.text, "translation");
      requireMaxLength(n.text, 4 * maxSourceTextLength, "translation");
      n.qualityScore = clamp(n.qualityScore, 0, 100);
      if (n.translatedAt <= 0)
        n.translatedAt = now;
      e.translations = withTranslation(e.translations, n);
    }
    return store(e, project, caller, "text.translated", translations.map!(x => x.language).join(", "));
  }

  ProjectText review(TenantId t, ProjectTextId id, string language, const Caller caller) {
    TranslationProject project;
    auto e = writable(t, id, caller, project);
    auto lang = normalizeLanguage(language);
    if (project.postEditingRequired && e.translations.any!(x => (lang.length == 0 || x.language == lang) && x.text.length && !x.reviewed
        && !x.postEdited))
      throw TranslationException.conflict("rule.postEditingOpen", e.name);
    string[] confirmed;
    e.translations = e.translations.dup;
    foreach (ref x; e.translations)
      if ((lang.length == 0 || x.language == lang) && x.text.length > 0 && !x.reviewed) {
        x.reviewed = true;
        confirmed ~= x.language;
      }
    if (confirmed.length == 0)
      throw TranslationException.conflict("rule.nothingToReview", e.name);
    return store(e, project, caller, "text.reviewed", confirmed.join(", "));
  }

  ProjectText finishPostEditing(TenantId t, ProjectTextId id, string language, const Caller caller) {
    return postEdited(t, id, language, caller, true, "text.postEdited");
  }

  ProjectText sendBack(TenantId t, ProjectTextId id, string language, const Caller caller) {
    return postEdited(t, id, language, caller, false, "text.sentBack");
  }

  private ProjectText postEdited(TenantId t, ProjectTextId id, string language, const Caller caller, bool finished, string event) {
    TranslationProject project;
    auto e = writable(t, id, caller, project);
    auto lang = normalizeLanguage(language);
    string[] changed;
    e.translations = e.translations.dup;
    if (project.postEditingRequired)
      foreach (ref x; e.translations)
        if ((lang.length == 0 || x.language == lang) && x.text.length > 0 && x.postEdited != finished) {
          x.postEdited = finished;
          x.reviewed = false;
          changed ~= x.language;
        }
    if (changed.length == 0)
      throw TranslationException.conflict("rule.nothingToReview", e.name);
    return store(e, project, caller, event, changed.join(", "));
  }
}
