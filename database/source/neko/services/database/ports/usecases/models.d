// SPDX-License-Identifier: Apache-2.0
module neko.services.database.ports.usecases.models;

import neko.services.database.domain : Principal;

public import neko.services.database.ports.model_routes;

@safe:

interface IModelUseCase {
    ModelRow[] list(Principal actor, ModelKind kind);
    ModelRow replace(Principal actor, ModelKind kind, ModelRow entry);
    void remove(Principal actor, ModelKind kind, string id);
    ModelRow create(Principal actor, ModelKind kind, ModelRow entry);
}
