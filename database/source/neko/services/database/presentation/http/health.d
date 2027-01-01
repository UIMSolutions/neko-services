/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// GET /health, /health/live and /health/ready: public, for load balancers, Kubernetes and Cloud Foundry.
/// 200 when up, 503 when not.
module neko.services.database.presentation.http.health;

import neko.services.database.application.dtos.health : HealthReport;
import neko.services.database.ports.usecases.health : IHealthUseCase;
import vibe.data.json : Json;
import vibe.http.router : URLRouter;
import vibe.http.server : HTTPServerRequest, HTTPServerResponse;
import vibe.http.status : HTTPStatus;

@safe:

void registerHealth(URLRouter router, IHealthUseCase health) {
    router.get("/health", (HTTPServerRequest req, HTTPServerResponse res) { write(res, health.ready()); });
    router.get("/health/ready", (HTTPServerRequest req, HTTPServerResponse res) { write(res, health.ready()); });
    router.get("/health/live", (HTTPServerRequest req, HTTPServerResponse res) { write(res, health.live()); });
}

Json healthJson(HealthReport r) {
    auto checks = Json.emptyArray;
    foreach (c; r.checks) {
        auto j = Json(["name": Json(c.name), "status": Json(c.up ? "UP" : "DOWN"), "milliseconds": Json(c.milliseconds)]);
        if (c.detail.length)
            j["detail"] = c.detail;
        checks ~= j;
    }
    return Json(["status": Json(r.up ? "UP" : "DOWN"), "mode": Json(r.mode), "storage": Json(r.storage),
        "version": Json(r.version_), "uptimeSeconds": Json(r.uptimeSeconds), "checks": checks]);
}

private void write(HTTPServerResponse res, HealthReport r) {
    res.headers["Cache-Control"] = "no-store";
    res.statusCode = r.up ? HTTPStatus.ok : HTTPStatus.serviceUnavailable;
    res.writeJsonBody(healthJson(r));
}
