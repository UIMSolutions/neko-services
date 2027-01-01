// SPDX-License-Identifier: Apache-2.0
module neko.services.database.composition.model_repository;

import neko.services.database.composition.models : LocalModels;
import neko.services.database.ports.usecases.models;
import neko.services.database.domain : Conflict, NotFound;
import neko.services.database.domain.documents.entities.document : Document;
import neko.services.database.application.geo : AddLocationCommand, UpdateLocationCommand;
import neko.services.database.domain.services.timeseries : TimePoint;
import neko.services.database.persistence.storages.tenant_storage : BlobTenantStorage;
import neko.services.database.persistence.repositories.model_checkpoint : ModelCheckpoint;
import std.algorithm : sort;
import std.datetime : Clock, SysTime;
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

    ModelRow write(string tenant, ModelKind kind, ModelRow entry, ModelWrite op) {
        // Never interleave two read-modify-write cycles if a storage adapter yields.
        synchronized (this) {
            if (tenant in writing) throw new Conflict("Concurrent model write");
            writing[tenant] = true;
        }
        scope (exit) synchronized (this) { writing.remove(tenant); }
        writable(tenant);
        auto models = LocalModels.open(storage.scopeFor(tenant));
        auto id = entry.id;
        bool removing = op == ModelWrite.remove;
        bool creating = op == ModelWrite.create;
        void check(bool present) {
            if (present && creating) throw new Conflict("Duplicate ID");
            if (!present && !creating) throw new NotFound("Missing ID");
        }
        if (!removing && kind != ModelKind.keys) ModelCheckpoint.checkEnvelope(entry.value);
        final switch (kind) {
        case ModelKind.keys:
            check(models.keys.exists(id));
            if (removing) models.keys.remove(id);
            else models.keys.set(id, entry.value);
            break;
        case ModelKind.documents:
            check(models.documents.contains(id));
            if (removing) models.documents.remove(id);
            else if (creating) models.documents.insert(Document(id, parseJSON(entry.value), Clock.currTime()));
            else models.documents.replace(id, parseJSON(entry.value), Clock.currTime());
            break;
        case ModelKind.locations:
            bool found;
            foreach (location; models.locations.list())
                if (location.id == id) { found = true; break; }
            check(found);
            if (removing) {
                models.locations.remove(id);
                break;
            }
            auto item = parseJSON(entry.value);
            auto fields = item.objectNoRef;
            enforce(fields.length == 3 + ("metadata" in fields ? 1 : 0), "Unknown location property");
            auto name = item["name"].str;
            auto lat = coordinate(item["latitude"]);
            auto lon = coordinate(item["longitude"]);
            auto meta = fields.get("metadata", J.emptyObject);
            if (creating) models.locations.add(AddLocationCommand(id, name, lat, lon, meta));
            else models.locations.update(id, UpdateLocationCommand(name, lat, lon, meta));
            break;
        case ModelKind.nodes:
            check((id in models.graph.adjacency()) !is null);
            if (removing) {
                if (!models.graph.removeNode(id)) throw new Conflict("Node referenced");
                break;
            }
            auto edges = parseJSON(entry.value);
            if (creating) models.graph.addNode(id);
            else models.graph.clearOutgoing(id);
            foreach (target; edges.arrayNoRef) models.graph.addEdge(id, target.str);
            break;
        case ModelKind.series:
            bool exists;
            foreach (stream; models.series.allSeries()) {
                if (models.series.buildSeriesKey(stream.name, stream.tags()) != id) continue;
                exists = true;
                if (!creating) models.series.deleteSeries(stream.name, stream.tags());
                break;
            }
            check(exists);
            if (removing) break;
            auto data = parseJSON(entry.value);
            enforce(data.objectNoRef.length == 3, "Expected name, tags and samples");
            auto metric = data["name"].str;
            string[string] tags;
            foreach (k, v; data["tags"].objectNoRef) tags[k] = v.str;
            enforce(metric.length && models.series.buildSeriesKey(metric, tags) == id, "Series ID mismatch");
            auto series = models.series.createSeries(metric, tags);
            long previous;
            foreach (pair; data["samples"].arrayNoRef) {
                auto sample = pair.arrayNoRef;
                enforce(sample.length == 2, "Expected sample pair");
                auto tick = sample[0].integer;
                enforce(!series.count || tick >= previous, "Unsorted series");
                series.addPoint(TimePoint(SysTime(tick), coordinate(sample[1])));
                previous = tick;
            }
            break;
        }
        models.save();
        return entry;
    }
}
