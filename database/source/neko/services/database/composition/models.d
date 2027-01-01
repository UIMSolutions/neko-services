// SPDX-License-Identifier: Apache-2.0
/// Offline, caller-owned models. Never cache or share across security contexts.
module neko.services.database.composition.models;

import neko.services.database.application.geo;
import neko.services.database.persistence.geo.memory;
import neko.services.database.persistence.keyvalue;
import neko.services.database.domain.services.timeseries;
import neko.services.database.domain.services.graph;
import neko.services.database.domain.documents.entities.collection;

import neko.services.database.persistence.storages.blobs.scoped : ScopedBlobStore;
import neko.services.database.persistence.repositories.model_checkpoint : ModelCheckpoint;
import neko.services.database.domain.documents.entities.document : Document;
import neko.services.database.domain.documents.types.fieldpath : FieldPath;
import std.datetime : SysTime;
import std.exception : enforce;
import std.json : J = JSONValue, JSONType;

@safe:

/// Lifetime and access control belong to the owning application.
/// These data sets are independent of SQL transactions and backups.
final class LocalModels {
    LocationService locations;
    GeoQueryService geo;
    KVStore keys;
    TimeSeriesDatabase series;
    GraphSnapshot graph;
    DocumentCollection documents;

    private ModelCheckpoint checkpoint;

    /// A failed restore never publishes a partially reconstructed instance.
    static LocalModels open(ScopedBlobStore storage) {
        auto models = new LocalModels();
        models.checkpoint = new ModelCheckpoint(storage);
        if (models.checkpoint.exists()) models.restore(models.checkpoint.read());
        return models;
    }

    /// The destination is fixed when opening the models, never taken from the payload.
    void save() {
        enforce(checkpoint !is null, "Transient local models have no storage");
        auto data = J.emptyObject;
        auto places = J.emptyArray;
        foreach (item; locations.list()) {
            places.array ~= J([J(item.id), J(item.name), J(item.latitude), J(item.longitude), item.metadata]);
        }
        data["locations"] = places;

        auto entries = J.emptyArray;
        foreach (key, value; keys.entries()) {
            auto meta = keys.getMetadata(key);
            entries.array ~= J([J(key), J(value), J(meta.created.stdTime), J(meta.lastAccess.stdTime)]);
        }
        data["keys"] = entries;

        auto streams = J.emptyArray;
        foreach (stream; series.allSeries()) {
            auto tags = J.emptyObject;
            foreach (key, value; stream.tags()) tags[key] = value;
            auto points = J.emptyArray;
            foreach (point; stream.samples())
                points.array ~= J([J(point.timestamp.stdTime), J(point.value)]);
            streams.array ~= J([J(stream.name), tags, points]);
        }
        data["series"] = streams;

        auto arcs = J.emptyObject;
        foreach (id, edges; graph.adjacency()) {
            auto targets = J.emptyArray;
            foreach (target; edges) targets.array ~= J(target);
            arcs[id] = targets;
        }
        data["graph"] = arcs;

        auto docs = J.emptyArray;
        foreach (doc; documents.all())
            docs.array ~= J([J(doc.id), doc.data, J(doc.createdAt.stdTime), J(doc.updatedAt.stdTime)]);
        data["documents"] = docs;
        auto fields = J.emptyArray;
        foreach (field; documents.indexedFields()) fields.array ~= J(field);
        data["indexes"] = fields;
        checkpoint.write(data);
    }

    private static double number(J value) {
        return value.type == JSONType.integer ? cast(double)value.integer : value.floating;
    }

    private static J[] row(J item, size_t width) {
        enforce(item.array.length == width, "Malformed model entry");
        return item.array;
    }

    private void restore(J data) {
        foreach (item; data["locations"].array) {
            auto a = row(item, 5);
            locations.add(AddLocationCommand(a[0].str, a[1].str, number(a[2]), number(a[3]), a[4]));
        }
        foreach (item; data["keys"].array) {
            auto a = row(item, 4);
            keys.restoreEntry(a[0].str, a[1].str, KVMetadata(SysTime(a[2].integer), SysTime(a[3].integer)));
        }
        foreach (item; data["series"].array) {
            auto a = row(item, 3);
            string[string] tags;
            foreach (key, value; a[1].object) tags[key] = value.str;
            auto stream = series.createSeries(a[0].str, tags);
            long last = long.min;
            foreach (pair; a[2].array) {
                auto sample = row(pair, 2);
                auto tick = sample[0].integer;
                enforce(tick >= last, "Unsorted model samples");
                stream.addPoint(TimePoint(SysTime(tick), number(sample[1])));
                last = tick;
            }
        }
        auto arcs = data["graph"].object;
        foreach (id; arcs.byKey) graph.addNode(id);
        foreach (id, edges; arcs)
            foreach (edge; edges.array) graph.addEdge(id, edge.str);

        foreach (item; data["documents"].array) {
            auto a = row(item, 4);
            auto id = a[0].str;
            documents.insert(Document(id, a[1], SysTime(a[2].integer)));
            if (a[2].integer != a[3].integer)
                documents.replace(id, a[1], SysTime(a[3].integer));
        }
        foreach (field; data["indexes"].array) documents.createIndex(FieldPath(field.str));
    }

    this() {
        auto repository = new InMemoryLocationRepository();
        locations = new LocationService(repository);
        geo = new GeoQueryService(repository, "local");
        keys = new KVStore();
        series = new TimeSeriesDatabase();
        documents = new DocumentCollection("documents");
    }
}

unittest {
    auto first = new LocalModels();
    auto second = new LocalModels();
    first.locations.add(AddLocationCommand("b", "Berlin", 52.52, 13.405));
    auto q = NearbyQuery(52.52, 13.405, 100);
    assert(first.geo.nearby(q).length == 1);
    assert(second.geo.nearby(q).length == 0);
    first.keys.set("region", "DE");
    assert(!second.keys.exists("region"));
    first.graph.addNode("a");
    assert(second.graph.findShortestPath("a", "a").length == 0);
}

unittest {
    import neko.services.database.persistence.storages.blobs.memory : MemoryBlobStore;
    import neko.services.database.ports.storages.blobs : putText, getText;
    import std.exception : assertThrown;
    import std.json : parseJSON;
    auto store = new MemoryBlobStore();
    auto a = new ScopedBlobStore(store, "tenants/a");
    auto b = new ScopedBlobStore(store, "tenants/b");
    auto first = LocalModels.open(a);
    first.locations.add(AddLocationCommand("x", "東京", 35.68, 139.69));
    first.keys.set("../b", "}{");
    auto accessed = first.keys.getMetadata("../b").lastAccess;
    auto time = SysTime(987654321);
    first.series.writePoint("m", ["x":"a=b"], TimePoint(time, 1.25));
    first.series.writePoint("m", ["x":"a=b"], TimePoint(time, -2));
    first.series.createSeries("empty", null);
    first.graph.addNode("a");
    first.graph.addNode("b");
    first.graph.addNode("c");
    first.graph.addEdge("a", "b", false);
    first.documents.insert(Document("d", parseJSON(`{"city":"Bonn"}`), time));
    first.documents.replace("d", parseJSON(`{"city":"Berlin"}`), SysTime(987654322));
    first.documents.createIndex(FieldPath("city"));
    first.save();
    assert(first.keys.getMetadata("../b").lastAccess == accessed);
    auto second = LocalModels.open(a);
    assert(second.geo.nearby(NearbyQuery(35.68, 139.69, 1))[0].location.name == "東京");
    assert(second.keys.getMetadata("../b").lastAccess == accessed);
    assert(second.keys.get("../b") == "}{");
    auto samples = second.series.query("m", ["x":"a=b"], time, time);
    assert(samples.length == 2 && samples[0].value == 1.25 && samples[1].value == -2);
    assert(second.series.hasSeries("empty", null));
    assert(second.graph.findShortestPath("b", "a") == ["b", "a"]);
    assert(second.graph.findShortestPath("c", "c") == ["c"]);
    assert(second.documents.get("d").updatedAt.stdTime == 987654322);
    assert(second.documents.get("d").data["city"].str == "Berlin");
    assert(second.documents.hasIndex(FieldPath("city")));
    assert(LocalModels.open(b).keys.count == 0);
    assertThrown((new LocalModels()).save());

    enum path = "models/checkpoint.json";
    auto original = a.getText(path);
    b.putText(path, original);
    assertThrown(LocalModels.open(b));
    auto damaged = parseJSON(original);
    damaged["revision"] = 2;
    a.putText(path, damaged.toString());
    assertThrown(LocalModels.open(a));
    damaged["revision"] = 1;
    damaged["data"]["indexes"] = J([J("")]);
    a.putText(path, damaged.toString());
    assertThrown(LocalModels.open(a));
    assert(second.keys.count == 1);
    a.putText(path, "{");
    assertThrown(LocalModels.open(a));
    assert(a.getText(path) == "{");
}

unittest {
    import neko.services.database.persistence.storages.blobs.file : FileBlobStore;
    import std.file : tempDir, rmdirRecurse, exists;
    import std.path : buildPath;
    import std.uuid : randomUUID;

    auto root = buildPath(tempDir, "local-model-test-" ~ randomUUID().toString);
    scope (exit) if (exists(root)) rmdirRecurse(root);
    auto first = LocalModels.open(new ScopedBlobStore(new FileBlobStore(), root));
    first.keys.set("k", "saved");
    first.save();
    first.keys.set("k", "not committed");
    auto reopened = LocalModels.open(new ScopedBlobStore(new FileBlobStore(), root));
    assert(reopened.keys.get("k") == "saved");
}
