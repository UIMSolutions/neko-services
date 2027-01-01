# Migrating uim-databases to Neko Database

Source [UIMSolutions/uim-databases at 145609a4](https://github.com/UIMSolutions/uim-databases/tree/145609a4ca345abd93effd0586b746c0a28ef1ad). Adapted D modules retain author notices. See [Apache 2.0](uim-databases-LICENSE.txt). The SDL manifest and repository license specify Apache 2.0. The conflicting example JSON manifest and its app configurations are excluded.

## Using local models

Import the following modules from the existing database library. Construct one instance per authorized context, confined to its owner thread. Discard it when that context ends. For example, inside a D function:

```d
import neko.services.database.composition.models : LocalModels;
import neko.services.database.application.geo : AddLocationCommand, NearbyQuery;

auto models = new LocalModels();
models.locations.add(AddLocationCommand("b", "Berlin", 52.52, 13.405));
auto matches = models.geo.nearby(NearbyQuery(52.52, 13.405, 100));
assert(matches.length == 1);
```

These in-memory objects have no implicit tenant lookup, locking, authorization, retention limits, automatic persistence, SQL transaction participation, replication or backup. Keep data volumes bounded by the calling application. Never share an instance between principals. Existing REST, OData and secured SQL interfaces are unchanged. Any future network integration needs an authenticated use case and explicit permissions.

## Optional tenant checkpoints

For an embedded writer with an already authorized tenant and an existing `BlobTenantStorage` named `storage`, use the same validated scope as the SQL engine.

```d
import neko.services.database.composition.models : LocalModels;

auto local = LocalModels.open(storage.scopeFor(authorizedTenant));
local.keys.set("region", "DE");
local.save();
```

A missing checkpoint starts empty. A malformed, oversized, unsupported or mismatched checkpoint raises an exception. Recover the previous known-good blob before reopening. Never silently replace a failed load with empty models. The transient constructor still works and rejects save.

- One writer per tenant. Serialize access and use the owning service's storage claim. Concurrent snapshots have no merge or conflict detection. Do not retain open handles across tenant deletion.
- Each save replaces `models/checkpoint.json` through the scoped blob store. Only explicit saves persist. Memory storage lasts for the lifetime of the backing store. The file adapter uses temporary-file replacement. Other adapters use the same blob contract.
- Revision 1 holds geo locations, key/value access times, tagged samples, directed adjacency lists, documents and indexed field names. Indexes are rebuilt. Timestamps preserve instants in 100 ns ticks, without the original display time zone. JSON inputs must be valid UTF-8. Limit the serialized checkpoint to 16 MiB and 64 levels of nesting. Keep input sizes below application memory limits before saving.
- The tenant label detects accidental cross-tenant copies. Storage access and integrity protection remain the deployment's responsibility. The blob contains plaintext data. No automatic SQL recovery, SQL backup, replication or network exposure is added.

## Coverage by source directory

| Source | Destination and behavior |
| --- | --- |
| geodb | `domain.geo`, `application.geo`, `ports.geo.repository` and `persistence.geo.memory`. Location CRUD, bounding boxes, nearest and radius queries use a grid and spherical distances in meters. Latitude comes first. SQL spatial operators remain outside this API. |
| object | `domain.documents`. JSON document collections, equality indexes, field paths, filtering, sorting, paging and batch insert. Legacy filesystem loaders and controllers are excluded. |
| kvstore | `persistence.keyvalue`. Per-instance string keys and values, batch operations and access metadata. Missing keys throw for get and are omitted by multiGet. Uses the shared checkpoint when enabled. |
| tsdb | `domain.services.timeseries`. Finite samples, inclusive time ranges, aggregates and downsampling anchored at the requested start. Internal series keys use byte lengths and sorted tags. Rebuild them from names and tags when migrating. |
| rtad | `domain.services.metrics`. Summary, population deviation, percentiles, differences, moving averages and EWMA. No background stream processor. |
| graph | `domain.services.graph`. Register nodes before adding edges. Shortest path by hop count on a local snapshot, directed by default. No property graph server, all-path enumeration or centrality engine. |
| vector | `domain.types.vector`. Extend existing REAL_VECTOR cosine and L2 with Manhattan and dot product in D. Existing single precision storage and zero-vector cosine semantics remain. No new SQL syntax. |
| relational, columndb | Use the [existing SQL and column store](../README.md) for typed tables, joins, compression and merges. No second catalog or legacy HANA shell adapter. |
| oltp | Use the existing secured SQL transaction path. Its single open transaction constraint still applies. Legacy lock pool and WAL formats are excluded. |
| olap | Use existing GROUP BY, HAVING, aggregates and calculation views. Legacy cube APIs are not exposed. |

Migrate records through validated application inputs. No data files are read or converted on startup. The former REST servers, examples and DUB roots remain in the source repository. This is a library migration with deliberate API differences.

## Verification

Run `DC=ldc2 bash database/scripts/test-multimodel.sh` or set `DC=dmd` from the repository root. This tests the models and scans database layer imports without downloading DUB packages. For the entire service, run `dub test --root=database --config=test --compiler=ldc2` with its dependencies installed.
