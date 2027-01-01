/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module neko.services.auditlog.ports.usecases.write_data_access_log;

import neko.services.auditlog;

mixin(ShowModule!());

@safe:

/// Driving port: record a GDPR data access (+ parent audit entry).
interface IWriteDataAccessLogUseCase {
  UsecaseResult writeLog(WriteDataAccessLogRequest req);
}
