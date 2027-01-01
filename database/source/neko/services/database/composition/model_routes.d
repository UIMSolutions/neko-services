// SPDX-License-Identifier: Apache-2.0
module neko.services.database.composition.model_routes;

public import neko.services.database.ports.model_routes;
import std.exception : enforce;
import std.traits : EnumMembers;

@safe:

/// Bind only at startup. Authorization and audit stay in ModelService.
struct ModelBinding {
    ModelKind kind;
    IModelRepository repository;
}

final class ModelRouter : IModelRepository {
    private IModelRepository[ModelKind] routes;

    this(ModelBinding[] bindings...) {
        enforce(bindings.length, "Empty model profile");
        foreach (binding; bindings) {
            enforce(binding.kind <= ModelKind.max && binding.kind >= ModelKind.min &&
                binding.repository !is null && !supports(binding.kind), "Invalid model binding");
            routes[binding.kind] = binding.repository;
        }
    }

    bool supports(ModelKind kind) const {
        return (kind in routes) !is null;
    }

    ModelKind[] capabilities() const {
        ModelKind[] result;
        foreach (kind; EnumMembers!ModelKind)
            if (supports(kind)) result ~= kind;
        return result;
    }

    private IModelRepository resolve(ModelKind kind, string tenant) {
        enforce(tenant.length && supports(kind), "Unavailable tenant or model");
        return routes[kind];
    }

    ModelRow[] list(string tenant, ModelKind kind) {
        return resolve(kind, tenant).list(tenant, kind);
    }

    ModelRow write(string tenant, ModelKind kind, ModelRow entry, ModelWrite op) {
        return resolve(kind, tenant).write(tenant, kind, entry, op);
    }
}

unittest {
    import std.exception : assertThrown;
    final class Probe : IModelRepository {
        string lastTenant;
        ModelWrite lastOp;
        ModelRow[] list(string tenant, ModelKind kind) {
            lastTenant = tenant;
            return [];
        }
        ModelRow write(string tenant, ModelKind kind, ModelRow row, ModelWrite op) {
            lastTenant = tenant;
            lastOp = op;
            return row;
        }
    }
    auto a = new Probe, b = new Probe;
    auto keys = ModelBinding(ModelKind.keys, a);
    auto docs = ModelBinding(ModelKind.documents, b);
    auto router = new ModelRouter(docs, keys);
    assert(router.capabilities == [ModelKind.keys, ModelKind.documents]);
    router.list("alpha", ModelKind.keys);
    foreach (op; EnumMembers!ModelWrite) {
        auto row = ModelRow("1", "test");
        assert(router.write("beta", ModelKind.documents, row, op) == row);
        assert(b.lastOp == op);
    }
    assertThrown(router.list("", ModelKind.keys));
    assertThrown(router.list("gamma", ModelKind.series));
    assertThrown(router.write("gamma", ModelKind.nodes, ModelRow.init, ModelWrite.create));
    assert(a.lastTenant == "alpha" && b.lastTenant == "beta");
    assertThrown(new ModelRouter(keys, keys));
    assertThrown(new ModelRouter(ModelBinding.init));
    assertThrown(new ModelRouter(ModelBinding(cast(ModelKind) 100, a)));
}
