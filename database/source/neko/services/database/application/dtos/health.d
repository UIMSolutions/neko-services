/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// State of the service for load balancers and orchestrators.
module neko.services.database.application.dtos.health;

@safe:

struct HealthCheck {
    string name;
    bool up;
    string detail; /// says what is wrong without naming hosts or credentials
    long milliseconds;
}

struct HealthReport {
    bool up;
    HealthCheck[] checks;
    string mode, storage, version_;
    long uptimeSeconds;
}
