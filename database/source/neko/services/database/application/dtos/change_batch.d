/****************************************************************************************************************
* Copyright: © 2018-2026 Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
* License: Subject to the terms of the Apache 2.0 license, as written in the included LICENSE.txt file.
* Authors: Ozan Nurettin Süel (aka UI-Manufaktur UG *R.I.P*)
*****************************************************************************************************************/
/// Changes for a replica as JSON.
module neko.services.database.application.dtos.change_batch;

import neko.services.database.ports.ports : ChangeBatch;
import vibe.data.json : Json;

@safe:

/// Gegenstück zu parseChangeBatch.
Json changeBatchJson(ChangeBatch batch) {
    auto changes = Json.emptyArray;
    foreach (c; batch.changes) {
        auto statements = Json.emptyArray;
        foreach (st; c.statements)
            statements ~= Json(st);
        auto j = Json.emptyObject;
        j["sequence"] = cast(long) c.sequence;
        j["statements"] = statements;
        changes ~= j;
    }
    auto j = Json.emptyObject;
    j["epoch"] = batch.epoch;
    j["sequence"] = cast(long) batch.sequence;
    j["resync"] = batch.resync;
    j["changes"] = changes;
    return j;
}
