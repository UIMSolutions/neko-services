/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.domain.types.ids.ids;

import neko.services.auditlog;
import uim.foundation.core.datatypes.identifiers.typed : StringId;

mixin(ShowModule!());
@safe:
/// Unique identifier type aliases for type safety.
alias AuditLogId = StringId!"";
/// Strongly-typed identifier for a Data Access Log aggregate root.
alias DataAccessLogId = StringId!"";
/// Strongly-typed identifier for a Data Change Log aggregate root.
alias DataChangeLogId = StringId!"";
/// Strongly-typed identifier for a Data Export Log aggregate root.
alias DataExportLogId = StringId!"";
/// Strongly-typed identifier for a Data Import Log aggregate root.
alias DataImportLogId = StringId!"";
/// Strongly-typed identifier for a Data Retention Log aggregate root.
alias DataRetentionLogId = StringId!"";
/// Strongly-typed identifier for a Data Retention Policy aggregate root.
alias RetentionPolicyId = StringId!"";
/// Strongly-typed identifier for an Audit Config aggregate root.
alias AuditConfigId = StringId!"";
/// Strongly-typed identifier for a Config Change Log aggregate root. 
alias ConfigChangeLogId = StringId!"";
/// Strongly-typed identifier for a Data Export Job aggregate root.
alias ExportJobId = StringId!"";
/// Strongly-typed identifier for a Data Import Job aggregate root.
alias ImportJobId = StringId!"";
/// Strongly-typed identifier for a Service aggregate root.
alias ServiceId = StringId!"";
/// Strongly-typed identifier for a Security Event aggregate root.
alias SecurityEventId = StringId!"";

