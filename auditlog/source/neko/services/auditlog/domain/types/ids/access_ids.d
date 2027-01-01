/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.domain.types.ids.access_ids;

import uim.foundation.core.datatypes.identifiers.typed : StringId;
import neko.service;
import neko.services.auditlog.domain;

@safe:

alias AuditUserId = StringId!"AuditUser";
alias AuditRoleId = StringId!"AuditRole";
alias AuditSessionId = StringId!"AuditSession";
alias AuditTenantId = StringId!"AuditTenant";
