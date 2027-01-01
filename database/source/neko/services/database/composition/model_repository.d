// SPDX-License-Identifier: Apache-2.0
module neko.services.database.composition.model_repository;

import neko.services.database.composition.models : LocalModels;
import neko.services.database.ports.usecases.models;
import neko.services.database.domain : Conflict;
import neko.services.database.domain.documents.entities.document : Document;
import neko.services.database.application.geo : AddLocationCommand;
import neko.services.database.persistence.storages.tenant_storage : BlobTenantStorage;
import neko.services.database.persistence.repositories.model_checkpoint : ModelCheckpoint;
import std.algorithm : sort;
import std.datetime : Clock;
import std.exception : enforce;
import std.json : J = JSONValue, JSONType, parseJSON;

@safe:

/// No long-lived tenant handles. Each operation uses the current committed snapshot.
/// The server owns a single writer. Keep the read/change/save sequence synchronous.
final class TenantModelRepository : IModelRepository {
    private BlobTenantStorage storage;
    private bool[string] writing;
    private void delegate(string) @safe writable;

    this(BlobTenantStorage storage, void delegate(string) @safe writable) {
        this.storage = storage;
        this.writable = writable;
    }

    ModelRow[] list(string tenant, ModelKind kind) {
        auto models = LocalModels.open(storage.scopeFor(tenant));
        ModelRow[] rows;
        final switch (kind) {
        case ModelKind.keys:
            foreach (id, value; models.keys.entries()) rows ~= ModelRow(id, value);
            break;
        case ModelKind.documents:
            foreach (doc; models.documents.all()) rows ~= ModelRow(doc.id, doc.data.toString());
            break;
        case ModelKind.locations:
            foreach (item; models.locations.list()) {
                auto value = J.emptyObject;
                value["name"] = item.name;
                value["latitude"] = item.latitude;
                value["longitude"] = item.longitude;
                value["metadata"] = item.metadata;
                rows ~= ModelRow(item.id, value.toString());
            }
            break;
        case ModelKind.nodes:
            foreach (id, targets; models.graph.adjacency())
                rows ~= ModelRow(id, J(targets).toString());
            break;
        case ModelKind.series:
            foreach (stream; models.series.allSeries()) {
                auto value = J.emptyObject;
                value["name"] = stream.name;
                value["tags"] = J(stream.tags());
                J[] points;
                foreach (point; stream.samples())
                    points ~= J([J(point.timestamp.stdTime), J(point.value)]);
                value["samples"] = J(points);
                rows ~= ModelRow(models.series.buildSeriesKey(stream.name, stream.tags()), value.toString());
            }
            break;
        }
        rows.sort!((a,b) => a.id < b.id);
        return rows;
    }

    private static double coordinate(J v) {
        return v.type == JSONType.integer ? cast(double)v.integer : v.floating;
    }

    ModelRow create(string tenant, ModelKind kind, ModelRow entry) {
        // Never interleave two read-modify-write cycles if a storage adapter yields.
        synchronized (this) {
            if (tenant in writing) throw new Conflict("Concurrent model write");
            writing[tenant] = true;
        }
        scope (exit) synchronized (this) { writing.remove(tenant); }
        writable(tenant);
        auto models = LocalModels.open(storage.scopeFor(tenant));
        auto id = entry.id;
        if (kind != ModelKind.keys) ModelCheckpoint.checkEnvelope(entry.value);
        final switch (kind) {
        case ModelKind.keys:
            if (models.keys.exists(id)) throw new Conflict("Duplicate key");
            models.keys.set(id, entry.value);
            break;
        case ModelKind.documents:
            if (models.documents.contains(id)) throw new Conflict("Duplicate document");
            models.documents.insert(Document(id, parseJSON(entry.value), Clock.currTime()));
            break;
        case ModelKind.locations:
            foreach (location; models.locations.list())
                if (location.id == id) throw new Conflict("Duplicate location");
            auto item = parseJSON(entry.value);
            auto fields = item.objectNoRef;
            enforce(fields.length == 3 + ("metadata" in fields ? 1 : 0), "Unknown location property");
            models.locations.add(AddLocationCommand(id, item["name"].str, coordinate(item["latitude"]),
                coordinate(item["longitude"]), fields.get("metadata", J.emptyObject)));
            break;
        case ModelKind.nodes:
            if (id in models.graph.adjacency()) throw new Conflict("Duplicate node");
            auto edges = parseJSON(entry.value);
            models.graph.addNode(id);
            foreach (target; edges.arrayNoRef) models.graph.addEdge(id, target.str);
            break;
        case ModelKind.series:
            throw new Exception("Time series are read-only");
        }
        models.save();
        return entry;
    }
}
