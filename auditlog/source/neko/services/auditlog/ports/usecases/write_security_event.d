/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.usecases.write_security_event;

import neko.services.auditlog;

mixin(ShowModule!());

@safe:

/// Driving port: record an enriched security event (+ parent audit entry).
interface IWriteSecurityEventUseCase {
  UsecaseResult writeEvent(WriteSecurityEventRequest req);
}
