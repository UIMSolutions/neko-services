/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Request counters, reported by /health.
module uim.platform.portal.infrastructure.monitoring.metrics;

import vibe.data.json : Json;

@safe:

class RequestMetrics {
  private ulong total, clientErrors, serverErrors;
  private long startedAt;

  this() {
    import uim.platform.portal.infrastructure.security.jwt : unixNow;

    startedAt = unixNow();
  }

  void record(int status) nothrow {
    total++;
    if (status >= 500)
      serverErrors++;
    else if (status >= 400)
      clientErrors++;
  }

  Json toJson() const {
    import uim.platform.portal.infrastructure.security.jwt : unixNow;

    auto j = Json.emptyObject;
    j["requests"] = total;
    j["clientErrors"] = clientErrors;
    j["serverErrors"] = serverErrors;
    j["uptimeSeconds"] = unixNow() - startedAt;
    return j;
  }
}
