/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Structured (JSON line) logging of service events.
module uim.platform.translation.support.logging;

import uim.platform.translation.base;
import uim.platform.translation.support;

mixin(ShowModule!());

@safe:

enum string logComponent = "uim-translation";

void logServiceEvent(string level, string message, Json fields = Json(null)) {
  logStructured(level == "warning" ? "warn" : level, logComponent, message, fields);
}
