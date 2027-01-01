/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*) 
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file. 
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.domain.types.ids.ids;

import neko.service;
import neko.services.auditlog.domain;
import uim.foundation.core.datatypes.identifiers.typed : StringId;

mixin(ShowModule!());
@safe:
/// Unique identifier type aliases for type safety.
alias AuditLogId = StringId!"AuditLog";
/// Strongly-typed identifier for a Data Access Log aggregate root.
alias DataAccessLogId = StringId!"DataAccessLog";
/// Strongly-typed identifier for a Data Change Log aggregate root.
alias DataChangeLogId = StringId!"DataChangeLog";
/// Strongly-typed identifier for a Data Export Log aggregate root.
alias DataExportLogId = StringId!"DataExportLog";
/// Strongly-typed identifier for a Data Import Log aggregate root.
alias DataImportLogId = StringId!"DataImportLog";
/// Strongly-typed identifier for a Data Retention Log aggregate root.
alias DataRetentionLogId = StringId!"DataRetentionLog";
/// Strongly-typed identifier for a Data Retention Policy aggregate root.
alias RetentionPolicyId = StringId!"RetentionPolicy";
/// Strongly-typed identifier for an Audit Config aggregate root.
alias AuditConfigId = StringId!"AuditConfig";
/// Strongly-typed identifier for a Config Change Log aggregate root. 
alias ConfigChangeLogId = StringId!"ConfigChangeLog";
/// Strongly-typed identifier for a Data Export Job aggregate root.
alias ExportJobId = StringId!"ExportJob";
/// Strongly-typed identifier for a Data Import Job aggregate root.
alias ImportJobId = StringId!"ImportJob";
/// Strongly-typed identifier for a Service aggregate root.
alias ServiceId = StringId!"Service";
/// Strongly-typed identifier for a Security Event aggregate root.
alias SecurityEventId = StringId!"SecurityEvent";


/// Text to typed id; empty text becomes an unassigned id instead of an error.
T toId(T)(string text) if (is(T.Representation == string)) {
  return text.length == 0 ? T.init : T.fromValue(text);
}

/// Text of an id; "" if it is unassigned.
string idText(T)(const T id) if (is(T.Representation == string)) {
  return id.isAssigned ? id.value : "";
}

/// True if the id was never assigned.
bool isEmpty(T)(const T id) if (is(T.Representation == string)) {
  return !id.isAssigned;
}
