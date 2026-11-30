/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.domain.entities.log_stream;

import neko.services.logging.domain.entities.base;
import neko.services.logging.domain.enumerations;
import neko.services.logging.domain.types;

@safe:

/// Named channel that log entries are routed into.
struct LogStream {
  mixin TenantScoped!LogStreamId;

  string name;
  string description;
  LogSourceType sourceType = LogSourceType.application;
  RetentionPolicyId retentionPolicyId;
  bool isActive = true;
}
