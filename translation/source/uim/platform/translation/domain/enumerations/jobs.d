/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Values of the asynchronous translation jobs.
module uim.platform.translation.domain.enumerations.jobs;

import uim.platform.translation.base;
import uim.platform.translation.domain;

mixin(ShowModule!());

@safe:

enum JobType : string {
  text = "text", /// one text block
  document = "document", /// a document (content and contentType)
  software = "software" /// all texts of a translation project
}

/// Lifecycle of an asynchronous translation job.
enum JobStatus : string {
  pending = "pending",
  processing = "processing",
  completed = "completed",
  failed = "failed",
  cancelled = "cancelled"
}
