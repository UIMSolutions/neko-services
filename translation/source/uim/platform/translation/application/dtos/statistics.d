/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Key figures of a tenant (overview, command line, OData).
module uim.platform.translation.application.dtos.statistics;

import uim.platform.translation.application.dtos;
import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

struct TranslationStatistics {
  TenantId tenantId;
  long projects;
  long projectsActive; /// active and inProgress
  long projectsCompleted;
  long projectsArchived;
  long texts;
  long textsTranslated; /// translated and reviewed
  long textsReviewed;
  long translations; /// translated (text, language) pairs
  long averageQuality;
  long glossaryEntries;
  long glossaryMandatory;
  long jobs;
  long jobsPending; /// pending and processing
  long jobsCompleted;
  long jobsFailed;
  long jobsCancelled;
  long charactersTranslated;
  string[] targetLanguages; /// in use by projects
  long lastTranslatedAt;
  long projectQuota; /// 0 = unlimited
  long textQuota;
}
