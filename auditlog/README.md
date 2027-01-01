# Audit log service

Records who did what and when, for several tenants: audit log entries, security events, accesses to personal data and
configuration changes, with retention rules, statistics, exports and backups. It follows the model of the SAP BTP Audit
Log Service and is written in D with vibe.d 0.10, in hexagonal architecture.

| dub configuration | Program | Purpose |
|---|---|---|
| `server` (default) | `neko-auditlog-server` | Web pages, login, tenants, roles, REST, OData v4 |
| `service` | `neko-auditlog-service` | REST, OData v4 and health checks without pages |
| `desktop` | `neko-auditlog-desktop` | The web pages in a native window for the current user, no login |
| `cli` | `neko-auditlog-cli` | Command line client of a running server or service |
| `library` | `libneko-auditlog.a` | Domain, use cases, storages and the REST client for other D projects |
| `test` | | Unit, integration and architecture tests |
| `gui` | `neko-auditlog-gui` | The earlier GTK window, an alternative to `desktop` |

## Quick start

Needs a D compiler with dub and the libraries of SQLite and OpenSSL (Debian, Ubuntu: `libsqlite3-dev libssl-dev`),
`desktop` also `libgtk-3-dev libwebkit2gtk-4.1-dev` and g++.

```sh
dub build
AL_ADMIN_PASSWORD='choose a password' AL_STORAGE=sqlite ./build/neko-auditlog-server
```

Open <http://127.0.0.1:8085> and sign in to the tenant `default` as `admin`. The password is needed only for the first
start, which creates the administrator. Without `AL_STORAGE` the data is in memory and gone after a restart.

The pages have a collapsible navigation on the left, a collapsible details panel on the right, a help menu with version,
mode and architecture, and a user menu with tenant, language (English, German, French, Japanese) and sign-out.

Run one `dub` at a time: parallel builds overwrite each other's package libraries.

### Command line

```sh
dub build --config=cli
alias al=./build/neko-auditlog-cli
al login --tenant default --user admin          # asks for the password
al logs write --category dataModification --message "Price changed" --severity warning
al logs list --from 2027-01-01 --json
al export audit_logs --format csv --out logs.csv
al import audit_logs logs.csv --dry-run          # checks without writing
al backup --out backup.json
al restore backup.json --yes                     # replaces the data of the tenant
al tenants create --id acme --name Acme --admin anna
al help
```

Exit codes: 0 success, 1 failure, 2 wrong usage.

### Client in D

```d
import neko.services.auditlog;

auto client = new AuditLogClient("https://audit.example.com");
client.login("acme", "anna", password);
LogRecord entry;
entry.category = "configuration";
entry.message = "Role changed";
client.api.writeLog(entry);
```

## Tenants, users and roles

Every record belongs to one tenant. The tenant comes from the login, never from a request parameter. Use cases check the
permission and the tenant, and the storages take the tenant with every call.

| Role | May |
|---|---|
| `platform-administrator` | Everything, including creating tenants; only in the default tenant |
| `administrator` | Everything inside the tenant |
| `auditor` | Read and export |
| `writer` | Write records, for services |

Administrators can define more roles from the same permissions. Nobody can grant a permission that they do not have.
After five wrong passwords a login is locked for a minute.

With an external identity provider (`AL_JWT_PUBLIC_KEY`, or a bound XSUAA service) the server accepts bearer tokens
signed with RS256. The scopes `AuditAdmin`, `AuditViewer` and `AuditWriter` become the last three roles.

## Backup, import and export

- **Export and import** handle one collection as JSON, YAML or CSV: `audit_logs`, `security_events`, `data_access_logs`,
  `config_change_logs`, `retention_policies`. Imported records get the tenant of the caller. Existing ids are skipped, and
  one invalid record stops the whole import.
- **Backup and restore** handle all data of a tenant as one JSON file, including its users, roles and password hashes:
  store it as safely as the database. Sessions and the list of tenants are not part of it. A backup of another tenant is refused unless the caller confirms it.

## Storage

| `AL_STORAGE` | Data | Notes |
|---|---|---|
| `memory` | nowhere | Default, for trying out and tests |
| `file` | `<AL_DATA_DIR>/tenants/<tenant>/*.jsonl` | One process. Takes over `<collection>.json` of version 1 and renames it to `.json.migrated` |
| `sqlite` | `<AL_DATA_DIR>/auditlog.db` | One process |
| `postgres` | `AL_DATABASE_URL` | Needs `libpq.so.5` at run time |
| `mongodb` | `AL_DATABASE_URL`, `AL_MONGO_DATABASE` | A restore is not one transaction |

## Configuration

Later sources win: defaults, [config/default.json](config/default.json) or `AL_CONFIG_FILE`, environment, bound Cloud
Foundry services. A wrong value stops the start with a message that names the variable.

| Variable | Default | Meaning |
|---|---|---|
| `AL_HOST`, `AL_PORT` or `PORT` | `127.0.0.1`, `8085` | Listener |
| `AL_STORAGE`, `AL_DATA_DIR` | `memory`, `data` | See above |
| `AL_DATABASE_URL` (secret) | | PostgreSQL or MongoDB |
| `AL_MONGO_DATABASE` | `auditlog` | |
| `AL_ADMIN_USER`, `AL_ADMIN_PASSWORD` (secret) | `admin`, none | First administrator |
| `AL_AUTH_MODE` | `session` | `headers` trusts `X-Tenant-Id` and `X-User-Id`: only behind a gateway that sets them |
| `AL_JWT_PUBLIC_KEY` (secret), `AL_JWT_ISSUER`, `AL_JWT_AUDIENCE` | | External login |
| `AL_SESSION_HOURS` | `12` | |
| `AL_SECURE_COOKIES` | `false` | `true` behind an HTTPS proxy |
| `AL_TLS_CERT`, `AL_TLS_KEY` | | HTTPS in the program itself |
| `AL_DEFAULT_TENANT`, `AL_DEFAULT_LANGUAGE` | `default`, `en` | Language: `en`, `de`, `fr` or `ja` |
| `AL_RETENTION_INTERVAL`, `AL_RETENTION_TENANTS` | `0` (off), all | Minutes between automatic retention runs |
| `AL_SHUTDOWN_DELAY` | `0` | Seconds to report "not ready" after SIGTERM before closing the port |
| `AL_MAX_UPLOAD_MB`, `AL_PUBLIC_DIR`, `AL_ODATA_PATH`, `AL_LOG_LEVEL`, `AL_SERVICE_NAME` | | |

Secrets are refused in the configuration file.

## Interfaces

- **REST** `/api/v1`, typed in
  [audit_log_api.d](source/neko/services/auditlog/presentation/rest/interfaces/audit_log_api.d): `auth/login`,
  `auditlog`, `security-events`, `data-access`, `config-changes`, `statistics`, `retention`, `retention-runs`, `configs`,
  `exports`, `data/<collection>`, `backup`, `restore`, `users`, `roles`, `tenants`. Send the token of `auth/login` as
  `Authorization: Bearer …`.
- **OData v4** `/odata/v4/auditlog/` with `$metadata`, `$filter`, `$orderby`, `$select`, `$count`, `$search`. No `$batch`.
- **Health**, without login: `/health/live` answers while the process runs, `/health/ready` and `/health` also check the
  storage and answer 503 when it fails or the program is shutting down.

## Deployment

All targets use the environment variables above. SIGTERM lets running requests finish.

### Podman and Docker

The build needs the sibling directory `../service`, so the context is the parent directory.

```sh
podman build --format docker -t uim-platform/auditlog -f Containerfile ..     # or: docker build -t … -f Containerfile ..
podman run -p 127.0.0.1:8085:8085 -v auditlog-data:/data \
  -e AL_ADMIN_PASSWORD='choose a password' uim-platform/auditlog
```

The image stores in SQLite below `/data`. Only the API: `--build-arg PROGRAM=service`.
With PostgreSQL: copy [.env.example](.env.example) to `.env`, fill it in and run `podman compose up -d --build`.

### Kubernetes

Push the image to your registry and enter it in [k8s/deployment.yaml](k8s/deployment.yaml). Copy
[k8s/secret.example.yaml](k8s/secret.example.yaml) to `k8s/secret.yaml` and fill it in.

```sh
for f in configmap secret deployment service; do kubectl apply -f k8s/$f.yaml; done
```

Put an ingress with HTTPS in front. For PostgreSQL set `AL_STORAGE: "postgres"` in the ConfigMap and `databaseUrl` in the
Secret; the volume for `/data` is then not needed. Keep one replica: the count of wrong passwords is per process.

### SAP BTP, Cloud Foundry

The server runs as a container image behind the approuter, which does the XSUAA login. Storage is a bound PostgreSQL
service, because the disk of an app is emptied at each restart. The commands are at the top of
[manifest.yml](manifest.yml). [mta.yaml](mta.yaml) does the same with `mbt` and also creates the services. Afterwards
assign the role collections *UIM Audit Log Administrator*, *Viewer* or *Writer*.

### Flatpak

```sh
scripts/install-flatpak.sh                  # builds the desktop program and installs it for the current user
flatpak run io.github.UIMSolutions.AuditLog
```

The sandbox has no network access. Exports and backups go to the download directory. After a change of dependencies run
`scripts/flatpak-sources.py`.

## Development

```sh
dub test --config=test
AL_TEST_POSTGRES_URL=postgresql://… AL_TEST_MONGODB_URL=mongodb://… dub test --config=test   # also these storages
scripts/fetch-vendor.sh                     # updates Tabler, htmx and the icons in public/
```

```
source/*.d                            entry points, one per configuration
source/neko/services/auditlog/
  domain/                             entities, value types, rules
  ports/                              interfaces: use cases, repositories, storage, gateways
  application/                        use cases, services, DTOs
  persistence/                        storages, repositories, mappers
  infrastructure/                     configuration, security, formats, logging, retention worker
  presentation/                       web, rest, odata, http, cli, webview, gui, i18n
  bootstrap/                          creates the adapters and connects them
views/ public/ resources/i18n/        pages, static files, translations
tests/                                integration and architecture tests
approuter/ k8s/ packaging/flatpak/ compose.yaml Containerfile manifest.yml mta.yaml   deployment
```

`domain`, `ports` and `application` do not import vibe.d; `tests/architecture_test.d` checks this and the direction of
the dependencies. In [resources/i18n](resources/i18n) the English text is the key, so a missing translation shows English.

More: [docs/naf.md](docs/naf.md) (architecture description, NAF v4), [docs/uml.md](docs/uml.md) (diagrams).

## License

Apache-2.0 © 2018-2026 Ozan Nurettin Süel
