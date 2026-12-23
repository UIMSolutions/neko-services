/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.infrastructure.logging.logging;

import vibe.core.log : LogLevel, setLogLevel, logWarn;

@safe:

/// Set the vibe.d log level from "trace|debug|info|warn|error".
void configureLogging(string level) {
  switch (level) {
  case "trace":
    setLogLevel(LogLevel.trace);
    break;
  case "debug":
    setLogLevel(LogLevel.debug_);
    break;
  case "warn":
    setLogLevel(LogLevel.warn);
    break;
  case "error":
    setLogLevel(LogLevel.error);
    break;
  case "info":
    setLogLevel(LogLevel.info);
    break;
  default:
    setLogLevel(LogLevel.info);
    logWarn("unknown log level '%s', using info", level);
  }
}
