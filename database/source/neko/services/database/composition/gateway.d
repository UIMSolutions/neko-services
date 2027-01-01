/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// The mode gateway: one address in front of several servers. This process has no data and no users; it forwards each
/// request to the server of its tenant (gatewayConfig, see infrastructure.gateway.routes).
module neko.services.database.composition.gateway;

import neko.services.database.application.dtos.health : HealthCheck, HealthReport;
import neko.services.database.domain.enumerations : ServerMode;
import neko.services.database.domain.services.about : productVersion;
import neko.services.database.infrastructure.configuration : DatabaseConfig;
import neko.services.database.infrastructure.gateway : GatewayConfigFile, GatewayProxy;
import neko.services.database.ports.usecases.health : IHealthUseCase;
import neko.services.database.presentation.http.health : registerHealth;
import neko.services.database.presentation.http.sqlapi : registerServerInfo;
import core.time : MonoTime, seconds;
import vibe.http.router : URLRouter;

@safe:

/// Routes of the gateway. `health` says "not ready" once the process ends.
URLRouter gatewayRoutes(DatabaseConfig config, IHealthUseCase health) {
    GatewayConfigFile file;
    try
        file = new GatewayConfigFile(config.gatewayConfig);
    catch (Exception e)
        throw new Exception("Gateway: cannot read the configuration " ~ config.gatewayConfig ~ ": " ~ e.msg);
    auto router = new URLRouter;
    registerHealth(router, health);
    registerServerInfo(router, ServerMode.gateway);
    new GatewayProxy(&file.current, config.gatewayConnectSeconds.seconds, config.gatewayReadSeconds.seconds).register(router);
    return router;
}

/// The gateway has no storage that could fail. The servers behind it report their own health.
final class GatewayHealth : IHealthUseCase {
    private bool draining;
    private MonoTime started;

    this() {
        started = MonoTime.currTime;
    }

    HealthReport live() {
        return report(true, "");
    }

    HealthReport ready() {
        return report(!draining, draining ? "shutting down" : "");
    }

    void drain() {
        draining = true;
    }

    private HealthReport report(bool up, string detail) {
        return HealthReport(up, [HealthCheck("lifecycle", up, detail)], "gateway", "none", productVersion,
            (MonoTime.currTime - started).total!"seconds");
    }
}
