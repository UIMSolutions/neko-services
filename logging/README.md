# NEKO Cloud Logging Service

Centralised log ingestion, search, distributed tracing and alerting for the NEKO platform —
modelled on the SAP Cloud Logging service for SAP BTP.

* **Backend** — D + vibe.d 0.10.x, hexagonal / Clean Architecture (`backend/`)
* **Frontend** — SAP Fiori 3 app on OpenUI5 1.120 (`frontend/`)
* **Approuter** — SAP Cloud Foundry approuter with XSUAA (`approuter/`)
* **Deployment** — `mta.yaml` (SAP BTP Cloud Foundry), `Dockerfile` / `Containerfile`, `k8s/`

Further documentation: [uml.md](uml.md) (class, component and sequence diagrams) ·
[nafv4.md](nafv4.md) (NATO Architecture Framework v4 description) ·
[approuter/README.md](approuter/README.md).

---

## Features

| Area | What it does |
|---|---|
| **Login & JWT** | User login (`/auth/login`, OAuth 2.0 `password` / `refresh_token` grants), HS256 access tokens (15 min), rotating refresh tokens (8 h) with reuse detection, logout / logout everywhere, password change, account lockout after 5 failed logins, per-IP login rate limit |
| **SSO** | On SAP BTP the approuter forwards the user's XSUAA token; the backend verifies it (RS256, `verificationkey` from `VCAP_SERVICES`) and maps `$XSAPPNAME.Read/Ingest/Write/Admin` to its scopes |
| **Authorization** | Roles `viewer`, `ingestor`, `operator`, `admin` → scopes `logging.Read`, `logging.Ingest`, `logging.Write`, `logging.Admin`; every use case checks its scope; strict tenant isolation (tenant = `zid` claim) |
| **Ingestion** | Single and batch (≤ 1000) log entries and spans; optional routing through **pipelines** (filter, redact (regex), enrich, minLevel) into a target stream |
| **Search** | Combined filters (text, minimum or exact level, stream, trace, correlation, source, component, tag, time range), paging, newest first — REST and OData v4 |
| **Tracing** | Span ingestion, trace summaries (root operation, services, errors, duration), trace drill-down |
| **Alerting** | Rules with `contains`, `regex` and `threshold` (count in a time window) conditions, level / stream scoping, suppression while open; alert lifecycle open → acknowledged → resolved; delivery to e-mail (logged), webhook (HMAC-signed) and Slack |
| **Configuration** | Log streams, dashboards, retention policies, alert rules, notification channels, pipelines (generic CRUD with validation, unique names, referential checks, write-only secrets) |
| **Retention** | Background worker purges logs / spans / resolved alerts / expired refresh tokens according to the shortest applicable policy |
| **Persistence** | In-memory store (per-tenant ring buffer for logs, O(1) id lookup) with atomic JSON snapshots (`storage=file`) |
| **Fiori UI** | Login page, overview KPIs, OData-backed log table with server-side paging, log detail, traces, alerts (acknowledge / resolve), configuration editor, user administration, change password, EN/DE |

## Architecture

```text
services/logging/
├── mta.yaml                    SAP BTP deployment (backend, approuter, XSUAA, logging-config)
├── backend/                    D / vibe.d service
│   ├── dub.sdl                 configurations: defaultRun (server), unittest
│   ├── config/default.json     default settings (overridden by env and VCAP_SERVICES)
│   ├── tests/                  test runner + end-to-end use case tests
│   └── source/
│       ├── app.d               composition of the HTTP server
│       └── neko/logging/
│           ├── domain/         entities, types (ids, time, query), enumerations, services, exceptions
│           ├── ports/          usecases (driving), repositories / gateways / storages (driven)
│           ├── application/    use cases, DTOs, bootstrap service
│           ├── infrastructure/ configuration, security (JWT, RS256, PBKDF2), clients, workers, container
│           ├── persistence/    repositories, storages (memory, JSON file), mappers, records
│           └── presentation/   http (REST controllers, auth, CORS), odata (v4 service), web (static Fiori app)
├── frontend/                   SAP Fiori 3 / OpenUI5 app (namespace neko.services.logging)
│   ├── model/session.js        JWT session: login, refresh, logout, auth fetch, CSRF, OData header
│   ├── view/ controller/ fragment/ i18n/ localService/ test/
└── approuter/                  xs-app.json, xs-security.json, default-env.json (local only)
```

Dependencies only point inwards: `presentation → application/ports → domain`,
`infrastructure/persistence → ports → domain`. The domain layer has no framework
dependency at all; `infrastructure/container.d` is the only place that wires concrete classes.

## Quick start (local)

```bash
cd backend
LOG_ADMIN_PASSWORD='change-me-1' LOG_JWT_SECRET="$(openssl rand -base64 48)" dub run
# → http://localhost:8094/index.html   (sign in as admin / change-me-1)
```

Without `LOG_ADMIN_PASSWORD` a random initial password is generated and printed **once** in the log.
Without `LOG_JWT_SECRET` a random signing key is used (tokens become invalid on restart).

### Calling the API

```bash
API=http://localhost:8094/api/v1
TOKEN=$(curl -s -H 'Content-Type: application/json' \
  -d '{"userName":"admin","password":"change-me-1"}' $API/auth/login | jq -r .access_token)

# ingest
curl -s -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
  -d '{"level":"error","message":"DB timeout after 30s","source":"orders","attributes":{"db":"pg"}}' $API/logs

# search
curl -s -H "Authorization: Bearer $TOKEN" "$API/logs?q=timeout&level=warning&top=20"

# OData v4
curl -s -H "Authorization: Bearer $TOKEN" \
  "http://localhost:8094/odata/v4/logging/LogEntries?\$filter=level eq 'error'&\$orderby=timestamp desc&\$top=10&\$count=true"
```

Log shippers use a user with the role `ingestor` (scope `logging.Ingest` only) and the
OAuth `password` grant: `POST /api/v1/auth/token` with
`grant_type=password&username=…&password=…`, then renew with `grant_type=refresh_token`.

## REST API (`/api/v1`)

All endpoints except those marked *public* require `Authorization: Bearer <access token>`.
Errors use one format: `{"error": {"code", "message", "details": [{"message"}]}}`
(400 validation, 401 authentication, 403 scope, 404, 409 conflict, 429 throttled).

| Method | Path | Scope | Description |
|---|---|---|---|
| POST | `/auth/login` | public | `{"userName","password","tenantId"?}` → `access_token`, `refresh_token`, `expires_in`, `scope`, `user` |
| POST | `/auth/token` | public | OAuth 2.0 token endpoint: `grant_type=password` or `refresh_token` (form or JSON) |
| POST | `/auth/refresh` | public | `{"refreshToken"}` → new token pair (old refresh token is revoked) |
| POST | `/auth/logout` | public | `{"refreshToken","everywhere"?}` → 204 |
| GET | `/auth/me` | any | current user incl. scopes |
| POST | `/auth/password` | any (local) | `{"currentPassword","newPassword"}` → 204, ends other sessions |
| GET | `/auth/config` | public | `authMode`, `xsuaa` |
| CRUD | `/users` | Admin | user administration (`PATCH` with `isActive`, `roles`, `password`, `unlock`) |
| POST | `/logs`, `/logs/batch` | Ingest | ingest one entry / an array (or `{"entries": []}`) |
| GET | `/logs`, `/search` | Read | search: `q, level, exactLevel, streamId, traceId, correlationId, source, component, tag, from, to, top, skip, order=asc` |
| GET | `/logs/{id}` | Read | one entry |
| POST | `/traces/spans`, `/traces/spans/batch` | Ingest | ingest spans |
| GET | `/traces?top=50`, `/traces/{traceId}` | Read | trace summaries / spans of a trace |
| GET | `/alerts?state=active\|open\|acknowledged\|resolved` | Read | alerts |
| POST | `/alerts/{id}/acknowledge`, `/alerts/{id}/resolve` | Write | alert lifecycle |
| CRUD | `/streams`, `/dashboards`, `/alert-rules`, `/channels`, `/pipelines` | Read / Write | configuration (`PUT` and `PATCH` merge onto the stored object) |
| CRUD | `/retention` | Read / Admin | retention policies |
| GET | `/overview` | Read | KPIs, level counts of the last hour, recent errors |
| POST | `/admin/retention` | Admin | run retention for the caller's tenant now |
| GET | `/meta/enums` | public | allowed values of all enumerations |
| GET | `/health` | public | liveness / readiness |

### OData v4 (`/odata/v4/logging`)

Read-only service for the Fiori UI: `$metadata` (public, generated from the domain structs),
entity sets `LogEntries`, `Traces`, `Alerts`, `AlertRules`, `LogStreams`, `Pipelines`,
`Dashboards`, `NotificationChannels`, `RetentionPolicies`.
Supported: `$filter` (`eq ne gt ge lt le`, `contains/startswith/endswith`, combined with `and`),
`$orderby`, `$top` (≤ 1000), `$skip`, `$count`, `$select`, `/$count`, key access `Set('id')`,
`IEEE754Compatible=true` (Int64 as string). Filters on `LogEntries` are pushed down to the log store.

## Configuration

Precedence: compiled defaults → `backend/config/default.json` (or `LOG_CONFIG_FILE`) →
environment variables → `VCAP_SERVICES` (user-provided service `logging-config`, bound `xsuaa`).

| Key / environment variable | Default | Description |
|---|---|---|
| `port` / `LOG_PORT`, `PORT` | `8094` | HTTP port |
| `host` / `LOG_HOST` | `0.0.0.0` | bind address |
| `storage` / `LOG_STORAGE` | `file` | `file` (JSON snapshots) or `memory` |
| `dataDir` / `LOG_DATA_DIR` | `data` | snapshot directory (contains password hashes — protect it) |
| `snapshotIntervalSeconds` / `LOG_SNAPSHOT_INTERVAL` | `15` | flush interval for changed collections |
| `maxEntriesPerTenant` / `LOG_MAX_ENTRIES_PER_TENANT` | `100000` | ring buffer size per tenant |
| `maxBatchSize` / `LOG_MAX_BATCH_SIZE` | `1000` | max. entries per batch |
| `defaultRetentionDays` / `LOG_DEFAULT_RETENTION_DAYS` | `30` | retention without matching policy |
| `retentionIntervalMinutes` / `LOG_RETENTION_INTERVAL` | `60` | retention worker interval (0 = off) |
| `authMode` / `LOG_AUTH_MODE` | `jwt` | `jwt`, or `none` for local development only (every request = admin of `X-Tenant-Id`) |
| `jwtSecret` / `LOG_JWT_SECRET` | random | HS256 key, ≥ 32 characters — **set it in production** |
| `jwtIssuer`, `jwtAudience` / `LOG_JWT_ISSUER`, `LOG_JWT_AUDIENCE` | `neko-logging` | `iss` / `aud` of issued tokens |
| `accessTokenTtlSeconds` / `LOG_ACCESS_TOKEN_TTL` | `900` | access token lifetime |
| `refreshTokenTtlSeconds` / `LOG_REFRESH_TOKEN_TTL` | `28800` | refresh token lifetime |
| `passwordIterations` / `LOG_PASSWORD_ITERATIONS` | `210000` | PBKDF2-SHA256 iterations (older hashes are upgraded on login) |
| `adminUser`, `adminPassword` / `LOG_ADMIN_USER`, `LOG_ADMIN_PASSWORD` | `admin`, random | initial administrator of the default tenant |
| `xsuaaEnabled`, `xsuaaVerificationKey` / `LOG_XSUAA_*` | from `VCAP_SERVICES` | accept approuter-forwarded XSUAA tokens |
| `corsOrigins` / `LOG_CORS_ORIGINS` | `http://localhost:8080` | allowed origins (e.g. `ui5 serve`) |
| `frontendDir` / `LOG_FRONTEND_DIR` | `../frontend` | serve the Fiori app (empty on CF, the approuter serves it) |
| `logLevel`, `accessLog` / `LOG_LOG_LEVEL`, `LOG_ACCESS_LOG` | `info`, `false` | technical logging |

## Build & test

```bash
cd backend
dub build                          # → build/neko-logging-service
dub test --config=unittest         # 26 modules: domain, security (JWT, RS256, PBKDF2 test vectors),
                                   # repositories, OData parser, end-to-end use case flow
```

Frontend tests: open `frontend/test/testsuite.qunit.html` through the running backend
(`http://localhost:8094/test/testsuite.qunit.html`) — QUnit (formatter, session incl. token refresh
and CSRF) and an OPA5 login journey (`?user=admin&password=…`).

## Deployment

### SAP BTP Cloud Foundry

```bash
mbt build && cf deploy mta_archives/neko-logging_2.0.0.mtar
cf update-user-provided-service logging-config \
  -p '{"jwtSecret":"<≥32 random chars>","adminPassword":"<initial password>"}'
cf restage logging-srv
```

Assign the role collections *NEKO Logging Viewer / Operator / Administrator* to users.

### Container / Kubernetes

```bash
docker build -t neko-platform/cloud-logging:2.0.0 .          # or: podman build -f Containerfile …
docker run -p 8094:8094 -e LOG_JWT_SECRET=… -e LOG_ADMIN_PASSWORD=… -v logging-data:/app/data neko-platform/cloud-logging:2.0.0

kubectl create secret generic cloud-logging-secrets \
  --from-literal=LOG_JWT_SECRET="$(openssl rand -base64 48)" --from-literal=LOG_ADMIN_PASSWORD='…'
kubectl apply -f k8s/
```

The in-memory store with file snapshots is designed for **one replica**. Scaling out requires
a shared repository implementation (e.g. PostgreSQL / OpenSearch) behind the existing ports.

## Security notes

* Only `HS256` (local) and `RS256` (XSUAA) are accepted; `alg: none` and algorithm confusion are rejected.
  Signature comparison is constant-time; `exp`, `nbf` (30 s skew), `iss` and `aud` are checked.
* Refresh tokens are opaque random values stored as SHA-256 hashes; presenting a rotated token
  revokes the whole session family. Disabling a user invalidates its access tokens immediately.
* Passwords: PBKDF2-HMAC-SHA256 with random salt; login timing does not reveal whether a user exists.
* The UI keeps tokens in `sessionStorage` (per tab), never in `localStorage`.
* Webhook secrets are write-only (masked as `********` in responses) and sign payloads (`X-Signature: sha256=…`).
* E-mail channels are only logged — implement `INotifier` against an SMTP relay or SAP Alert Notification.

## Migration from 1.x

The previous flat layout (`source/`, root `dub.sdl`) depended on the removed `neko-platform:service`
sub-package and no longer built. It is archived in `.legacy/logging-legacy-20261125.tar.gz`.
Changes: port 8094 kept; `LOGGING_HOST/LOGGING_PORT` → `LOG_HOST/LOG_PORT`; the `X-Tenant-Id`
header is replaced by the tenant in the JWT; alert actions moved to `/alerts/{id}/acknowledge|resolve`;
`/channels`, `/pipelines`, … keep their paths.

## License

Apache 2.0 — see the repository root `LICENSE`.
