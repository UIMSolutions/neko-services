// SPDX-License-Identifier: Apache-2.0
module neko.services.database.profile;

import neko.data.capabilities : DataCapabilities, DataModel;
import neko.services.database.composition.model_routes : ModelRouter, ModelKind;
import std.exception : enforce;

@safe:

private DataModel modelFor(ModelKind kind) {
    final switch (kind) {
        case ModelKind.keys: return DataModel.keyValue;
        case ModelKind.documents: return DataModel.document;
        case ModelKind.locations: return DataModel.spatial;
        case ModelKind.nodes: return DataModel.graph;
        case ModelKind.series: return DataModel.timeSeries;
    }
}

/// Startup metadata only. Never infer permission, native storage or connectivity.
DataCapabilities profileOf(const ModelRouter router) {
    enforce(router !is null, "Missing model router");
    DataCapabilities result;
    foreach (kind; router.capabilities())
        enforce(result.add(modelFor(kind)), "Ambiguous database model");
    return result;
}

/// Check the entire profile before exposing a configured endpoint.
ModelRouter requireModels(ModelRouter router, scope const(string)[] required) {
    enforce(profileOf(router).satisfies(required), "Unsatisfied database profile");
    return router;
}

unittest {
    import neko.services.database.composition.model_routes;
    import std.exception : assertThrown;
    final class NoIO : IModelRepository {
        ModelRow[] list(string tenant, ModelKind kind) { assert(0); }
        ModelRow write(string tenant, ModelKind kind, ModelRow entry, ModelWrite op) { assert(0); }
    }
    auto repository = new NoIO;
    auto keys = ModelBinding(ModelKind.keys, repository);
    auto edge = new ModelRouter(keys);
    assert(requireModels(edge, ["key-value"]) is edge);
    assertThrown(requireModels(edge, ["key-value", "document"]));
    assertThrown(requireModels(edge, ["unknown"]));
    assertThrown(requireModels(edge, null));
    assertThrown(profileOf(null));
    auto all = new ModelRouter(keys, ModelBinding(ModelKind.documents, repository),
        ModelBinding(ModelKind.locations, repository), ModelBinding(ModelKind.nodes, repository),
        ModelBinding(ModelKind.series, repository));
    assert(profileOf(all).satisfies(["key-value", "document", "spatial", "graph", "time-series"]));
    assert(!profileOf(all).supports(DataModel.relational));
    assert(!profileOf(all).supports(DataModel.vector));
}
