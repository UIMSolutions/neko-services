/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Driving port: health of the service.
module neko.services.database.ports.usecases.health;

import neko.services.database.application.dtos.health;

@safe:

interface IHealthUseCase {
    /// The process works; a restart would not help.
    HealthReport live();
    /// The service can answer requests: its storage responds and it is not shutting down.
    HealthReport ready();
    /// From now on not ready: the orchestrator sends no new requests while the running ones finish.
    void drain();
}
