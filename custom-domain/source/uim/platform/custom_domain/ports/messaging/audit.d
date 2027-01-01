/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Outbound audit trail of the service (domain.created, certificate.activated, login.failed,
/// user.created, …): written to the structured log and the persistent audit
/// log. Entries carry ids, states and field names — never credentials.
module uim.platform.custom_domain.ports.messaging.audit;

import uim.platform.custom_domain.application.dtos;
import uim.platform.custom_domain.base;
import uim.platform.custom_domain.domain;
import uim.platform.custom_domain.ports;

mixin(ShowModule!());

@safe:

/// What an entry tells besides its subject: name → value.
alias AuditData = string[string];

interface IAuditTrail {
  /// type: e.g. "instance.created"; actor: who; subject: the resource id.
  void record(string type, TenantId t, UserId actor, string subject, AuditData data) nothrow;
}

/// Discards all entries.
class NullAuditTrail : IAuditTrail {
  void record(string type, TenantId t, UserId actor, string subject, AuditData data) nothrow {
  }
}
