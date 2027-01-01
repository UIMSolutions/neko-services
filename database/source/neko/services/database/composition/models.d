// SPDX-License-Identifier: Apache-2.0
/// Offline, caller-owned models. Never cache or share across security contexts.
module neko.services.database.composition.models;

import neko.services.database.application.geo;
import neko.services.database.persistence.geo.memory;
import neko.services.database.persistence.keyvalue;
import neko.services.database.domain.services.timeseries;
import neko.services.database.domain.services.graph;
import neko.services.database.domain.documents.entities.collection;

@safe:

/// Lifetime and access control belong to the owning application.
/// These transient data sets are independent of SQL transactions and backups.
final class LocalModels {
    LocationService locations;
    GeoQueryService geo;
    KVStore keys;
    TimeSeriesDatabase series;
    GraphSnapshot graph;
    DocumentCollection documents;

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
