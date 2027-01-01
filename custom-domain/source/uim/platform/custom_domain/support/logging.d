/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Structured (JSON line) logging of service events.
module uim.platform.custom_domain.support.logging;

import uim.platform.custom_domain.base;
import uim.platform.custom_domain.support;

mixin(ShowModule!());

@safe:

enum string logComponent = "uim-custom-domain";

void logServiceEvent(string level, string message, Json fields = Json(null)) {
  logStructured(level == "warning" ? "warn" : level, logComponent, message, fields);
}
