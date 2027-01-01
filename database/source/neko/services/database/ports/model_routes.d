// SPDX-License-Identifier: Apache-2.0
module neko.services.database.ports.model_routes;

@safe:

enum ModelWrite { create, replace, remove }

enum ModelKind { keys, documents, locations, nodes, series }

struct ModelRow {
    string id;
    string value;
}

interface IModelRepository {
    ModelRow[] list(string tenant, ModelKind kind);
    ModelRow write(string tenant, ModelKind kind, ModelRow entry, ModelWrite op);
}
