/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
module uim.platform.portal.presentation.http.health;

import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server;
import uim.platform.portal.infrastructure;

@safe:

class HealthController {
  private Container c;

  this(Container c) {
    this.c = c;
  }

  void registerRoutes(URLRouter r) {
    r.get("/health", &health);
  }

  private void health(HTTPServerRequest req, HTTPServerResponse res) {
    auto j = Json.emptyObject;
    j["status"] = "UP";
    j["service"] = c.config.serviceName;
    j["storage"] = c.config.storage;
    j["metrics"] = c.metrics.toJson;
    res.writeJsonBody(j);
  }
}
