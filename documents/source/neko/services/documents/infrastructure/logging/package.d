/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Technical logging of the service itself (not the logs it stores).
module neko.services.documents.infrastructure.logging;

import vibe.core.log;

@safe:

void configureLogging(string level) @trusted {
  switch (level) {
  case "debug", "trace": setLogLevel(LogLevel.debug_); break;
  case "warn", "warning": setLogLevel(LogLevel.warn); break;
  case "error": setLogLevel(LogLevel.error); break;
  default: setLogLevel(LogLevel.info); break;
  }
}

/// Mask a secret for log output ("abcd…" → "ab****").
string redact(string secret) pure {
  return secret.length <= 2 ? "****" : secret[0 .. 2] ~ "****";
}

///
unittest {
  assert(redact("supersecret") == "su****");
  assert(redact("x") == "****");
}
