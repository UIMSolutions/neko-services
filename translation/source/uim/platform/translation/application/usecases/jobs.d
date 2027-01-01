/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Asynchronous translation jobs. A job cannot be changed after it was
/// submitted; the worker or a request processes it.
module uim.platform.translation.application.usecases.jobs;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

/// A job that runs longer was interrupted and is started again.
enum long staleJobSeconds = 3600;

class ManageJobsUseCase : ResourceInteractor!(TranslationJob, TranslationJobId, JobInput), IManageJobs {
  protected IManageProjects projects;
  protected Translator translator;
  protected ProjectTranslationService service;

  this(TranslationRepositories repos, IClock clock, IAuditTrail audit, ITranslationUnitOfWork unitOfWork, TranslationPolicy policy,
    IManageProjects projects, Translator translator, ProjectTranslationService service) {
    super(repos, clock, audit, unitOfWork, policy);
    this.projects = projects;
    this.translator = translator;
    this.service = service;
  }

  protected override IEntityRepository!(TranslationJob, TranslationJobId) store() {
    return repos.jobs;
  }

  protected override string term() {
    return "job";
  }

  protected override string eventPrefix() {
    return "job";
  }

  protected override string requiredScope() {
    return writeScope;
  }

  protected override JobInput toInput(const TranslationJob e) {
    return JobInput(e.jobType, e.projectId.value, e.sourceLanguage, e.targetLanguage, e.provider, e.domainName, e.contentType, e.content, e.encoding, e.fileName, e.fileId.value, e.temporary);
  }

  protected override void fromInput(TenantId t, ref TranslationJob e, JobInput i, bool creating, const Caller caller) {
    e.jobType = parseDomainEnumOr!JobType(i.jobType, JobType.document, "jobType");
    e.targetLanguage = normalizeLanguage(i.targetLanguage);
    string projectName;
    if (e.jobType == JobType.software) {
      requireText(i.projectId, "project");
      auto project = projects.resolve(t, i.projectId, caller);
      project.requireWritable();
      if (e.targetLanguage.length)
        project.requireTarget(e.targetLanguage);
      e.projectId = project.id;
      e.sourceLanguage = project.sourceLanguage;
      e.provider = project.provider;
      e.domainName = project.domainName;
      projectName = project.name;
      if (i.fileId.length) {
        auto file = repos.files.findById(t, ProjectFileId(i.fileId));
        if (file.isNull || file.projectId != project.id)
          throw TranslationException.notFound("file", i.fileId);
        e.fileId = file.id;
      }
    } else {
      e.sourceLanguage = normalizeLanguage(i.sourceLanguage);
      e.provider = parseDomainEnumOr!TranslationProvider(i.provider, policyOf(t).limits.defaultProvider, "provider");
      e.domainName = i.domainName.strip.toUpper;
      e.contentType = i.contentType.strip.length ? i.contentType.strip : "text/plain";
      e.content = i.content;
      e.encoding = e.jobType == JobType.document ? i.encoding.strip : "";
      e.fileName = i.fileName.strip;
      e.temporary = i.temporary;
      auto type = e.jobType == JobType.document ? e.contentType : "text/plain";
      completeLanguages(e.content, type, e.encoding, e.sourceLanguage, e.targetLanguage);
      if (e.encoding.length || e.temporary || e.sourceLanguage.length == 0) { // what is broken is refused at once
        requireText(e.content, "content");
        auto d = openDocument(e.content, type, e.encoding, e.targetLanguage, policy.limits.maxDocumentLength);
        e.characterCount = d.characters;
        if (e.sourceLanguage.length == 0)
          e.sourceLanguage = recognizedLanguage(d.sample);
      } else
        e.characterCount = i.content.walkLength;
      if (e.characterCount > policy.limits.maxDocumentLength)
        throw TranslationException.invalid("error.tooLong", "@field.content", policy.limits.maxDocumentLength.to!string);
    }
    e.name = jobName(e.jobType, e.sourceLanguage, e.targetLanguage, projectName);
  }

  override TranslationJob update(UpdateCommand!JobInput c) {
    throw TranslationException.conflict("rule.jobFixed");
  }

  protected override AuditData beforeRemove(TenantId t, const TranslationJob e, const Caller caller) {
    if (e.status == JobStatus.processing)
      throw TranslationException.conflict("rule.wrongState", "@term.job", e.name, "@enum.processing");
    return null;
  }

  // ── processing ─────────────────────────────────────────────────────────

  TranslationJob process(TenantId t, TranslationJobId id, const Caller caller) {
    caller.require(writeScope);
    auto e = get(t, id, caller);
    requireStatus("job", e.name, e.status, JobStatus.pending);
    return run(e, caller);
  }

  JobRunReport processPending(TenantId t, size_t limit, const Caller caller) {
    caller.require(writeScope);
    JobRunReport report;
    removeExpired(t, caller);
    // jobs that a stopped process left behind
    foreach (j; repos.jobs.findByStatus(t, JobStatus.processing))
      if (now - j.startedAt > staleJobSeconds * hnsecsPerSecondL) {
        j.status = JobStatus.pending;
        repos.jobs.save(j);
      }
    foreach (j; repos.jobs.findByStatus(t, JobStatus.pending)) {
      if (limit > 0 && report.processed >= limit)
        break;
      // another request may have taken or cancelled it in the meantime
      if (repos.jobs.findById(t, j.id).status != JobStatus.pending)
        continue;
      auto done = run(j, caller);
      report.processed++;
      if (done.status == JobStatus.completed)
        report.completed++;
      else
        report.failed++;
      report.messages ~= done.name ~ ": " ~ done.status ~ (done.statusMessage.length ? " — " ~ done.statusMessage : "");
    }
    return report;
  }

  private long[TenantId] lastCleaning;

  /// Temporary documents that are too old, looked for once per hour.
  private void removeExpired(TenantId t, const Caller caller) {
    enum hour = 3600 * hnsecsPerSecondL;
    if (now - lastCleaning.get(t, 0) < hour)
      return;
    lastCleaning[t] = now;
    foreach (j; repos.jobs.findAll(t))
      if (j.temporary && j.status != JobStatus.processing && now - j.createdAt > temporaryJobDays * 24 * hour) {
        repos.jobs.removeById(t, j.id);
        emit("job.expired", t, caller.user, j.id.value, auditData(j));
      }
  }

  /// Process one job; a failure is stored in the job.
  protected TranslationJob run(TranslationJob j, const Caller caller) {
    j.status = JobStatus.processing;
    j.statusMessage = "";
    j.startedAt = now;
    j.attempts++;
    stampUpdated(j, caller.user, now);
    repos.jobs.save(j);
    try {
      if (j.jobType == JobType.software) {
        auto project = required(repos.projects.findById(j.tenantId, j.projectId), "project", j.projectId.value);
        project.requireWritable();
        if (project.status == ProjectStatus.draft)
          project = projects.activate(j.tenantId, project.id, caller);
        auto r = service.translate(project, repos.texts.findByProject(j.tenantId, project.id).filter!(x => j.fileId.isNull || x.fileId == j.fileId).array,
          j.targetLanguage.length ? [j.targetLanguage] : project.targetLanguages, false, caller.user);
        j.characterCount = r.characters;
        j.qualityScore = averageQuality(r.scores);
        j.glossaryHits = r.glossaryHits;
        j.statusMessage = "%d translation(s) for %d text(s)".format(r.translations, r.texts);
      } else {
        auto r = translator.translateDocument(j.tenantId, j.content, j.contentType, j.sourceLanguage, j.targetLanguage, j.provider,
          j.domainName, j.encoding);
        j.translatedContent = r.translatedContent;
        j.qualityScore = r.qualityScore;
        j.glossaryHits = r.glossaryHits;
        j.statusMessage = "%d characters translated".format(r.characterCount);
      }
      j.qualityLevel = qualityLevelOf(j.qualityScore);
      j.status = JobStatus.completed;
    } catch (TranslationException e) {
      j.status = JobStatus.failed;
      j.statusMessage = e.msg;
    } catch (Exception e) { // the provider or the storage: the job can be retried
      j.status = JobStatus.failed;
      j.statusMessage = "Internal error";
      emit("job.error", j.tenantId, caller.user, j.id.value, ["message": e.msg]);
    }
    auto current = repos.jobs.findById(j.tenantId, j.id);
    if (current.isNull) // deleted in the meantime
      return j;
    if (current.status == JobStatus.cancelled)
      return current;
    j.completedAt = now;
    stampUpdated(j, caller.user, now);
    repos.jobs.save(j);
    auto data = auditData(j);
    data["message"] = j.statusMessage;
    emit("job." ~ cast(string) j.status, j.tenantId, caller.user, j.id.value, data);
    return j;
  }

  private TranslationJob changeStatus(TenantId t, TranslationJobId id, const Caller caller, string event, JobStatus wanted,
    const JobStatus[] from) {
    caller.require(writeScope);
    auto e = get(t, id, caller);
    requireStatus("job", e.name, e.status, from);
    e.status = wanted;
    e.statusMessage = "";
    e.translatedContent = "";
    e.completedAt = wanted == JobStatus.pending ? 0 : now;
    stampUpdated(e, caller.user, now);
    repos.jobs.save(e);
    emit(event, t, caller.user, id.value, auditData(e));
    return e;
  }

  TranslationJob cancel(TenantId t, TranslationJobId id, const Caller caller) {
    return changeStatus(t, id, caller, "job.cancelled", JobStatus.cancelled, [JobStatus.pending, JobStatus.processing]);
  }

  TranslationJob retry(TenantId t, TranslationJobId id, const Caller caller) {
    return changeStatus(t, id, caller, "job.resubmitted", JobStatus.pending, [JobStatus.failed, JobStatus.cancelled]);
  }
}
