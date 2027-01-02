/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.ports.repositories.spans;

import neko.services.logging.domain;
import neko.services.logging.ports.repositories.repository;

@safe:

interface ISpanRepository : ITenantRepository!Span {
  Span[] findByTrace(TenantId tenant, TraceId traceId);
  /// Most recent spans first.
  Span[] recent(TenantId tenant, size_t limit);
}
