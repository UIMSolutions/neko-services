/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: demo data for an empty tenant.
module uim.platform.translation.ports.services.demo_data;

import uim.platform.translation.base;
import uim.platform.translation.domain;
import uim.platform.translation.ports;

mixin(ShowModule!());

@safe:

struct DemoDataResult {
  size_t projects;
  size_t texts;
  size_t glossaryEntries;
  size_t jobs;
}

interface IDemoData {
  /// A project with translated texts, glossary entries and a job. Write; refused if the tenant has data.
  DemoDataResult seed(TenantId t, const Caller caller);
}
