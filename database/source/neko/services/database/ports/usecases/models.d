// SPDX-License-Identifier: Apache-2.0
module neko.services.database.ports.usecases.models;

import neko.services.database.domain : Principal;

@safe:

enum ModelWrite { create, replace, remove }

enum ModelKind { keys, documents, locations, nodes, series }

struct ModelRow {
    string id;
    string value;
}

interface IModelUseCase {
    ModelRow[] list(Principal actor, ModelKind kind);
    ModelRow replace(Principal actor, ModelKind kind, ModelRow entry);
    void remove(Principal actor, ModelKind kind, string id);
    ModelRow create(Principal actor, ModelKind kind, ModelRow entry);
}

interface IModelRepository {
    ModelRow[] list(string tenant, ModelKind kind);
    ModelRow write(string tenant, ModelKind kind, ModelRow entry, ModelWrite op);
}
