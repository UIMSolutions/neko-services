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

Use the existing bearer session. The server takes the active tenant from the authenticated principal. The system account has no model access. Tenant admins have all four model permissions. Require `readModels` for every operation and add `createModels`, `updateModels` or `deleteModels` for the corresponding mutation. SQL grants, viewer and editor roles alone grant neither. OData omits unauthorized sets from the service document and metadata.

| REST under `/api/v1/models/` | OData under `/odata/v4/cloud/` | Methods | Meaning of the string in `value` |
| --- | --- | --- | --- |
| keys | ModelKeys | CRUD | Plain text |
| documents | ModelDocuments | CRUD | JSON object |
| locations | ModelLocations | CRUD | JSON object with name, latitude, longitude and optional metadata object |
| nodes | ModelNodes | CRUD | JSON array of outgoing node IDs. Targets must exist when adding the edges. |
| series | ModelSeries | CRUD | JSON object with name, tags and samples as pairs of 100 ns ticks and value. For a new series concatenate the byte-length-prefixed name and each key and value in sorted tag-key order. For example `1:m` names an untagged series `m`. |

Each entity has two string properties, `id` and `value`. For example, POST the following JSON to `/api/v1/models/documents` with Content-Type application/json, then read `/odata/v4/cloud/ModelDocuments('d1')?$select=id,value`.

```json
{"id":"d1","value":"{\"city\":\"Berlin\"}"}
```

Inserts require a nonempty ID of at most 256 UTF-8 bytes and a value of at most 65,536 bytes. Duplicate IDs return 409. POST creates a new entity (201). Use GET, PUT and DELETE on the REST item path (append the URL-encoded ID) or the OData key path. OData also supports PATCH for the single mutable property. Supply the entire value. If present, the body ID must match the path. Missing items return 404. Removing a node with incoming references returns 409. Replace the referring adjacency lists first. Changes save all models together. Replicas reject writes. Read operations load the full checkpoint before filtering and paging. The audit entry records the model kind and action without the submitted value. Keep the model store small and use a single server writer.

### Repeatable series writes

POST this row to `/api/v1/models/series`. Use PUT at `/api/v1/models/series/1:m` to replace the entire sequence. Repeating the PUT retains exactly the supplied samples, including intentional duplicate timestamps. Ticks must be nondecreasing. This is a whole-series replacement with no automatic merge.

```json
{"id":"1:m","value":"{\"name\":\"m\",\"tags\":{},\"samples\":[[123,5],[124,6]]}"}
```

## Offline backup and full replication

Use the embedded maintenance API only with exclusive access to both trusted storage scopes. Stop writers, close old model handles and verify the tenant authorization before maintenance. Reopen handles afterward. The caller manages monotonically increasing backup numbers and offsite retention.

```d
import neko.services.database.composition.models : ModelMaintenance;
auto ops = new ModelMaintenance(primary.scopeFor(tenant));
ops.backup(1);
ops.replicateTo(secondary.scopeFor(tenant), 1); // initial seed
// After new primary saves and renewed exclusive access
ops.backup(2);
ops.replicateTo(secondary.scopeFor(tenant), 2, 1); // require exact previous bytes
ops.restoreBackup(1, 3); // safety copy of the current primary under serial 3
```

Backups are local plaintext blobs at `models/backups/<serial>.json` inside the tenant directory. Tenant purge removes these too. Keep an independent copy. Transfer validates the backup, rejects different tenant names and detects divergence from the specified previous backup. A repeated transfer of identical bytes returns false. Use separate stores with the same trusted tenant identity. No network scheduler, SQL log synchronization or joint SQL/model transaction is provided.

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
