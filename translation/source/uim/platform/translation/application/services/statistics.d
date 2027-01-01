/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Computes the key figures of a tenant from the stored resources.
module uim.platform.translation.application.services.statistics;

import uim.platform.translation.application;
import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

class StatisticsService : ITranslationStatistics {
  protected TranslationRepositories repos;
  protected TranslationPolicy policy;

  this(TranslationRepositories repos, TranslationPolicy policy) {
    this.repos = repos;
    this.policy = policy;
  }

  TranslationStatistics compute(TenantId t) {
    TranslationStatistics s;
    s.tenantId = t;
    int[] scores;
    foreach (p; repos.projects.findAll(t)) {
      s.projects++;
      final switch (p.status) {
      case ProjectStatus.draft:
        break;
      case ProjectStatus.active, ProjectStatus.inProgress:
        s.projectsActive++;
        break;
      case ProjectStatus.completed:
        s.projectsCompleted++;
        break;
      case ProjectStatus.archived:
        s.projectsArchived++;
        break;
      }
      foreach (l; p.targetLanguages)
        if (!s.targetLanguages.canFind(l))
          s.targetLanguages ~= l;
      s.lastTranslatedAt = max(s.lastTranslatedAt, p.lastTranslatedAt);
    }
    s.targetLanguages.sort();
    foreach (e; repos.texts.findAll(t)) {
      s.texts++;
      if (e.status == TextStatus.translated || e.status == TextStatus.reviewed)
        s.textsTranslated++;
      if (e.status == TextStatus.reviewed)
        s.textsReviewed++;
      auto characters = e.sourceText.walkLength;
      foreach (x; e.translations)
        if (x.text.length > 0) {
          s.translations++;
          scores ~= x.qualityScore;
          s.charactersTranslated += characters;
        }
    }
    foreach (g; repos.glossary.findAll(t)) {
      s.glossaryEntries++;
      if (g.mandatory)
        s.glossaryMandatory++;
    }
    foreach (j; repos.jobs.findAll(t)) {
      s.jobs++;
      final switch (j.status) {
      case JobStatus.pending, JobStatus.processing:
        s.jobsPending++;
        break;
      case JobStatus.completed:
        s.jobsCompleted++;
        if (j.jobType != JobType.software) {
          scores ~= j.qualityScore;
          s.charactersTranslated += j.characterCount;
        }
        s.lastTranslatedAt = max(s.lastTranslatedAt, j.completedAt);
        break;
      case JobStatus.failed:
        s.jobsFailed++;
        break;
      case JobStatus.cancelled:
        s.jobsCancelled++;
        break;
      }
    }
    s.averageQuality = averageQuality(scores);
    if (t.value != policy.providerTenant) {
      auto entry = repos.tenants.findById(TenantId(policy.providerTenant), TenantEntryId(t.value));
      if (!entry.isNull) {
        s.projectQuota = entry.quota.projects;
        s.textQuota = entry.quota.texts;
      }
    }
    return s;
  }
}
