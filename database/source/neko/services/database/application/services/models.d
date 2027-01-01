// SPDX-License-Identifier: Apache-2.0
module neko.services.database.application.services.models;

import neko.services.database.application.services.cloud.common : CloudAudit, requireTenantPermission;
import neko.services.database.domain;
import neko.services.database.ports.usecases.models;
import std.conv : to;
import std.exception : enforce;

@safe:

final class ModelService : IModelUseCase {
    private IModelRepository repository;
    private bool delegate(string) @safe active;
    private CloudAudit audit;

    this(IModelRepository repository, bool delegate(string) @safe active, CloudAudit audit) {
        this.repository = repository;
        this.active = active;
        this.audit = audit;
    }

    private void authorize(Principal actor) {
        requireTenantPermission(actor, Permission.readModels);
        if (!actor.tenant.length || !active(actor.tenant))
            throw new AccessDenied("Inactive tenant");
    }

    ModelRow[] list(Principal actor, ModelKind kind) {
        authorize(actor);
        return audit.run!(ModelRow[])(actor, "models", "list", kind.to!string, "", () {
            try return repository.list(actor.tenant, kind);
            catch (Exception e) throw new Exception("Cannot read model checkpoint");
        });
    }

    ModelRow create(Principal actor, ModelKind kind, ModelRow entry) {
        return write(actor, kind, entry, ModelWrite.create);
    }

    ModelRow replace(Principal actor, ModelKind kind, ModelRow entry) {
        return write(actor, kind, entry, ModelWrite.replace);
    }

    void remove(Principal actor, ModelKind kind, string id) {
        write(actor, kind, ModelRow(id, ""), ModelWrite.remove);
    }

    private ModelRow write(Principal actor, ModelKind kind, ModelRow entry, ModelWrite op) {
        authorize(actor);
        final switch (op) {
        case ModelWrite.create: requireTenantPermission(actor, Permission.createModels); break;
        case ModelWrite.replace: requireTenantPermission(actor, Permission.updateModels); break;
        case ModelWrite.remove: requireTenantPermission(actor, Permission.deleteModels); break;
        }
        return audit.run!ModelRow(actor, "models", op.to!string, kind.to!string, "", () {
            enforce(entry.id.length > 0 && entry.id.length <= 256 && entry.value.length <= 65536,
                "Invalid model ID or value length");
            try return repository.write(actor.tenant, kind, entry, op);
            catch (NotFound e) throw new NotFound("Missing model entry");
            catch (Conflict e) throw new Conflict("Conflicting model entry or concurrent write");
            catch (AccessDenied e) throw new AccessDenied("Model writes forbidden");
            catch (Exception e) throw new Exception("Invalid model entry or unavailable checkpoint");
        });
    }
}
