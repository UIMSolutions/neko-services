/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Typed identifiers (value objects).
///
/// Every id is a thin wrapper around a string. `toString` / `fromString`
/// make them serialize as plain JSON strings.
module neko.services.logging.domain.types.ids;

import uim.domain.types.ids.tenant;
import uim.domain.types.ids.tenant;
import uim.foundation.core.datatypes.identifiers.typed;

mixin(ShowModule!());

@safe:

alias LogEntryId = StringId!"LogEntry";
alias LogStreamId = StringId!"LogStream";
alias TraceId = StringId!"Trace";
alias SpanId = StringId!"Span";
alias DashboardId = StringId!"Dashboard";
alias RetentionPolicyId = StringId!"RetentionPolicy";
alias AlertRuleId = StringId!"AlertRule";
alias AlertId = StringId!"Alert";
alias NotificationChannelId = StringId!"NotificationChannel";
alias PipelineId = StringId!"Pipeline";
alias RefreshTokenId = StringId!"RefreshToken";

/// Generate a new random identifier (UUID v4).
string newId() @trusted {
  import std.uuid : randomUUID;

  return randomUUID().toString();
}

///
unittest {
  auto id = LogEntryId("abc");
  assert(!id.isEmpty && id.toString == "abc");
  assert(LogEntryId.fromString("x") == LogEntryId("x"));
  assert(TenantId.init.isEmpty);
  assert(newId().length == 36 && newId() != newId());
}
