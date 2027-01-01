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

These in-memory objects have no implicit tenant lookup, locking, authorization, retention limits, automatic persistence, SQL transaction participation, replication or backup. Keep data volumes bounded by the calling application. Never share an instance between principals. The server adapters below open a fresh instance per operation. SQL permissions remain separate.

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
- The tenant label detects accidental cross-tenant copies. Storage access and integrity protection remain the deployment's responsibility. The blob contains plaintext data. SQL recovery, SQL backup and replication do not include these models.

## REST and OData V4

Use the existing bearer session. The server takes the active tenant from the authenticated principal. The system account has no model access. The tenant admin has both new permissions. Assign `readModels` for tenant-wide reads and also `createModels` for inserts. SQL grants, viewer and editor roles alone grant neither. OData omits unauthorized sets from the service document and metadata.

| REST under `/api/v1/models/` | OData under `/odata/v4/cloud/` | Methods | Meaning of the string in `value` |
| --- | --- | --- | --- |
| keys | ModelKeys | GET, POST | Plain text |
| documents | ModelDocuments | GET, POST | JSON object |
| locations | ModelLocations | GET, POST | JSON object with name, latitude, longitude and optional metadata object |
| nodes | ModelNodes | GET, POST | JSON array of outgoing node IDs. Targets must exist when adding the edges. |
| series | ModelSeries | GET | JSON object with name, tags and samples as pairs of 100 ns ticks and value. Treat the ID as opaque. |

Each entity has two string properties, `id` and `value`. For example, POST the following JSON to `/api/v1/models/documents` with Content-Type application/json, then read `/odata/v4/cloud/ModelDocuments('d1')?$select=id,value`.

```json
{"id":"d1","value":"{\"city\":\"Berlin\"}"}
```

Inserts require a nonempty ID of at most 256 UTF-8 bytes and a value of at most 65,536 bytes. Duplicate IDs return 409. Each successful insert saves all models together before returning 201. There is no overwrite, update or delete API. Replicas reject writes. Read operations load the full checkpoint before filtering and paging. The audit entry records the model kind and action without the submitted value. Keep the model store small and use a single server writer.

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
