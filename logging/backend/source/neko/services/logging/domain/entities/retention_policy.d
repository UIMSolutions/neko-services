/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.logging.domain.entities.retention_policy;

import neko.services.logging.domain.entities.base;
import neko.services.logging.domain.enumerations;
import neko.services.logging.domain.types;

@safe:

/// How long data is kept before the retention worker purges it.
struct RetentionPolicy {
  mixin TenantScoped!RetentionPolicyId;

  string name;
  string description;
  DataType dataType = DataType.all;
  int retentionDays = 30;
  bool isDefault;
  bool isActive = true;
}
