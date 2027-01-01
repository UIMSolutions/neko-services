/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Translation projects: names are unique in the tenant, archived projects are
/// read-only, and a project is deleted with its texts unless a job is open.
module uim.platform.translation.application.usecases.projects;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class ManageProjectsUseCase : ResourceInteractor!(TranslationProject, TranslationProjectId, ProjectInput), IManageProjects {
  protected ProjectTranslationService service;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    ProjectTranslationService service) {
    super(repos, clock, audit, unitOfWork, policy);
    this.service = service;
  }

  protected override IEntityRepository!(TranslationProject, TranslationProjectId) store() {
    return repos.projects;
  }

  protected override string term() {
    return "project";
  }

  protected override string eventPrefix() {
    return "project";
  }

  protected override string requiredScope() {
    return writeScope;
  }

  protected override ProjectInput toInput(const TranslationProject e) {
    return ProjectInput(e.name, e.description, e.projectType, e.sourceLanguage, e.targetLanguages.dup, e.provider, e.domainName,
      e.repositoryUrl, e.baseBranch, e.abapSystemId);
  }

  protected override void fromInput(TenantId t, ref TranslationProject e, ProjectInput i, bool creating, const Caller caller) {
    e.requireWritable();
    auto source = normalizeLanguage(i.sourceLanguage);
    if (!creating && source != e.sourceLanguage && e.textCount > 0)
      throw TranslationException.conflict("rule.sourceLanguageFixed", e.name);
    e.name = i.name.strip;
    e.description = i.description.strip;
    e.projectType = parseDomainEnumOr!ProjectType(i.projectType, ProjectType.api, "projectType");
    e.sourceLanguage = source;
    e.targetLanguages = i.targetLanguages.map!(l => normalizeLanguage(l)).filter!(l => l.length > 0).array;
    e.provider = parseDomainEnumOr!TranslationProvider(i.provider, policyOf(t).limits.defaultProvider, "provider");
    e.domainName = i.domainName.strip.toUpper;
    e.repositoryUrl = i.repositoryUrl.strip;
    e.baseBranch = i.baseBranch.strip;
    if (e.projectType == ProjectType.git && e.baseBranch.length == 0)
      e.baseBranch = "main";
    e.abapSystemId = i.abapSystemId.strip;
  }

  protected override void beforeSave(TenantId t, ref TranslationProject e, bool creating, const string[] changed, const Caller caller) {
    auto same = repos.projects.findByName(t, e.name);
    if (!same.isNull && same.id != e.id)
      throw TranslationException.exists("project", e.name);
    if (creating) {
      auto limit = tenantQuotaOf(t).projects;
      if (TenantQuota.exceeded(limit, repos.projects.countAll(t)))
        throw TranslationException.ruleViolation("rule.quotaProjects", t.value, limit.to!string);
    }
  }

  override TranslationProject update(UpdateCommand!ProjectInput c) {
    auto before = repos.projects.findById(c.tenantId, TranslationProjectId(c.id)).targetLanguages;
    auto e = super.update(c);
    if (e.targetLanguages == before)
      return e;
    batch(() {
      service.restatus(e);
      service.refresh(c.tenantId, e.id);
    });
    return repos.projects.findById(c.tenantId, e.id);
  }

  protected override AuditData beforeRemove(TenantId t, const TranslationProject e, const Caller caller) {
    auto open = repos.jobs.findByProject(t, e.id).filter!(j => j.isOpen);
    if (!open.empty)
      throw TranslationException.conflict("rule.projectOpenJobs", e.name, open.front.name);
    auto texts = repos.texts.findByProject(t, e.id);
    foreach (x; texts)
      repos.texts.removeById(t, x.id);
    return ["texts": texts.length.to!string];
  }

  // ── life cycle ─────────────────────────────────────────────────────────

  private TranslationProject changeStatus(TenantId t, TranslationProjectId id, const Caller caller, string event,
    ProjectStatus wanted, const ProjectStatus[] from) {
    caller.require(writeScope);
    auto e = get(t, id, caller);
    requireStatus("project", e.name, e.status, from);
    e.status = progressStatus(wanted, e.completionPercent, e.textCount);
    stampUpdated(e, caller.user, now);
    repos.projects.save(e);
    emit(event, t, caller.user, id.value, auditData(e));
    return e;
  }

  TranslationProject activate(TenantId t, TranslationProjectId id, const Caller caller) {
    return changeStatus(t, id, caller, "project.activated", ProjectStatus.active, [ProjectStatus.draft]);
  }

  TranslationProject archive(TenantId t, TranslationProjectId id, const Caller caller) {
    return changeStatus(t, id, caller, "project.archived", ProjectStatus.archived,
      [ProjectStatus.draft, ProjectStatus.active, ProjectStatus.inProgress, ProjectStatus.completed]);
  }

  TranslationProject reopen(TenantId t, TranslationProjectId id, const Caller caller) {
    return changeStatus(t, id, caller, "project.reopened", ProjectStatus.active, [ProjectStatus.archived]);
  }

  TranslationProject translate(TenantId t, TranslationProjectId id, bool force, const Caller caller) {
    caller.require(writeScope);
    auto e = get(t, id, caller);
    e.requireWritable();
    if (e.status == ProjectStatus.draft) {
      e.status = ProjectStatus.active;
      repos.projects.save(e);
    }
    auto run = service.translate(e, repos.texts.findByProject(t, id), e.targetLanguages, force, caller.user);
    e = repos.projects.findById(t, id);
    auto data = auditData(e);
    data["translations"] = run.translations.to!string;
    emit("project.translated", t, caller.user, id.value, data);
    return e;
  }

  TranslationProject resolve(TenantId t, string idOrName, const Caller caller) {
    auto e = repos.projects.findById(t, TranslationProjectId(idOrName));
    if (e.isNull)
      e = repos.projects.findByName(t, idOrName.strip);
    return required(e, "project", idOrName);
  }
}
