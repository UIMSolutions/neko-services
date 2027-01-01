# Composable persistence for Neko Database

The server now routes the five ModelKind values through ModelRouter behind ModelService.
The default profile maps keys, documents, locations, nodes and series to the same
TenantModelRepository. This keeps permission checks, writer guards, checkpoint format,
backup and replication behavior intact. SQL and vector search remain separate APIs.
Capabilities describe routing only. Never infer authorization or backend health from them.

## Building small applications

Use path dependencies on the directory containing this manifest, as in
[check/dub.sdl](check/dub.sdl). Choose only the packages needed.

| Subpackage | Responsibility |
| --- | --- |
| neko-database-modules:routes | Model contracts and explicit repository selection |
| neko-database-modules:storage | Blob port, tenant scope and in-memory adapter |
| neko-database-modules:sqlite | SQLite adapter and file lock helper, links libsqlite3 |
| neko-database-modules:postgres | PostgreSQL adapter, loads libpq at runtime |
| neko-database-modules:offline-keys | Scoped key repository with atomic outbox |

The packages compile selected source files from the database tree. Keep that tree together.
The full database library already includes those modules. Avoid linking both copies.
The full server still links SQLite. Neither SQL adapter exposes arbitrary SQL through this port.

## Embedded offline writer

See [check/source/app.d](check/source/app.d) for a runnable example. After authorization,
use storage.scopeFor(authorizedTenant) from BlobTenantStorage. Claim the parent store once,
confine changes and acknowledgments to one synchronous writer and close the parent on exit.
Never derive a storage root from a request. One OfflineKeys instance represents one tenant.
Bind it only to ModelKind.keys. Duplicate, missing and unsupported routes fail closed.

The revision 1 state at offline-keys/state.json is separate from the server model checkpoint.
Each mutation replaces keys and pending events together using the atomic blob write contract.
Use only for small datasets. The combined limit is 4 MiB. A full queue blocks further changes
until drained. Relay pending events in order and acknowledge the oldest sequence only after
durable acceptance. Consumers must deduplicate by installation, tenant and sequence and rotate
installation identity on rollback or reinitialization. Delivery can repeat after a crash.
The optional [key relay](relay/README.md) handles ordered delivery. No automatic migration, cross-store transaction or multi-writer conflict resolution
is provided. Back up this state separately. The server does not switch existing tenants to it.

## Verification

Run from database/modules with LDC and SQLite development libraries installed.

```sh
for module in routes storage offline-keys; do
    dub test ":$module" --compiler=ldc2 --skip-registry=all
done
(cd check && dub run --compiler=ldc2 --skip-registry=all)
```

HDB_TEST_POSTGRES_URL enables the same integration test on a disposable PostgreSQL
database. The test claims the store and deletes its random test subtree.

## Model libraries and optional startup validation

Use `:key-value`, `:document`, `:spatial`, `:graph`, `:time-series` and `:vector`
independently. These libraries compile the original source modules. Document and
spatial share `:json-values`. The vector package contains vector operations only.
Adding a package does not publish an endpoint or migrate existing data.

The optional [profile adapter](profile/dub.sdl) expects sibling checkouts of
neko-services and [neko-data-foundation](https://github.com/UIMSolutions/neko-data-foundation/tree/ba0004642d62f86ac0a902cbf464a58528128863).
Only the dependency-free capabilities contract is linked. Test from
`database/modules/profile` with `dub test --compiler=ldc2 --skip-registry=all`.

```d
import neko.services.database.profile : requireModels;
// configuredRouter is built by the composition root.
auto checked = requireModels(configuredRouter, ["key-value", "document"]);
```

This startup check rejects an empty list, missing models, unknown identifiers and
duplicates before attempting repository access. Keys map to key-value, documents
to document, locations to spatial, nodes to graph and series to time-series.
SQL and vector operations lie outside this router. Continue to enforce tenant
authorization and health checks separately. Existing server configuration remains unchanged.
