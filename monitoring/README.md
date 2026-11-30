# NEKO Cloud Monitoring Service

Monitoring service of the NEKO platform: register **monitored resources**, push **metrics**,
run **health checks** (active HTTP probes or agent-reported), evaluate **alert rules** and
notify **channels** — with a **D / vibe.d 0.10.5** backend in hexagonal Clean Architecture,
**JWT login**, an **OData v4** service and an **SAP Fiori 3 (OpenUI5)** frontend.

| | |
|---|---|
| Backend | `backend/` — D, vibe.d 0.10.5, no other dependencies; module root `neko.monitoring` |
| Frontend | `frontend/` — OpenUI5 1.120, `sap_fiori_3`, namespace `neko.monitoring` |
| Approuter | `approuter/` — `@sap/approuter`, XSUAA |
| Deployment | `mta.yaml` (SAP BTP Cloud Foundry), `Dockerfile` / `Containerfile`, `k8s/` |
| Port | `8093` |
| Docs | this file · [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NAF v4 architecture description) |

## Features

- **Login & JWT** — user name / password login (`/api/v1/auth/login` or OAuth 2.0 `/auth/token`),
  HS256 access tokens (15 min) and rotating refresh tokens (8 h) with reuse detection; PBKDF2-SHA256
  password hashes, account lock after 5 failed logins, login rate limit. Behind the approuter the
  backend also accepts **XSUAA tokens** (RS256, verified against the bound instance's `verificationkey`).
- **Roles & scopes** — `viewer` (Read), `agent` (Ingest), `operator` (Read, Ingest, Write),
  `admin` (all). Scope claims `monitoring.<Scope>` locally, `$XSAPPNAME.<Scope>` with XSUAA.
- **Multi-tenant** — every object belongs to the tenant of the token (`zid` claim); tenants are isolated.
- **Monitored resources** with lifecycle state and **derived health** (worst status of their enabled checks).
- **Metrics** — single and batch push (per-item error report), unit/category taken from **metric
  definitions** (7 built-ins: `cpu.usage`, `memory.usage`, `disk.usage`, `http.requests`,
  `http.response_time`, `http.error_rate`, `availability`), queries, window summaries (min/max/avg/sum/last),
  latest value per series.
- **Health checks** — `availability` and `customHttp` are **probed actively** by a scheduler
  (status-code spec like `2xx`/`200,204`, body must contain text, response-time thresholds);
  `jmx`, `process`, `database`, `certificate` are push-only (an agent reports a status or a value
  that is evaluated against the check's thresholds). Optional **host allowlist** for probes.
- **Alerting** — threshold rules over an aggregated window (`average|sum|min|max|last|count`),
  warning and critical levels, `consecutiveBreaches`, one active alert per rule × resource
  (repeats increase `occurrences`, a higher severity escalates and re-notifies), **auto-resolve**
  on recovery; failing health checks raise / resolve alerts as well. Evaluated on every push and periodically.
- **Notification channels** — e-mail (logged; plug in an SMTP gateway), webhook (HMAC-SHA256
  `X-Signature`), Slack; per-channel minimum severity; secrets are write-only.
- **Retention** — metric points, check results, resolved alerts and expired refresh tokens are purged periodically.
- **Persistence** — in-memory repositories with atomic JSON snapshots (`storage=file`) or volatile (`memory`).
- **Fiori 3 UI** — login, overview (KPI tiles, resource health, active alerts), resources and
  resource object page, metrics (OData v4, server-side paging), health checks (run now, history),
  alerts (acknowledge / resolve / evaluate), configuration (JSON editor), user administration,
  password change, sign-out (everywhere). English and German.

## Architecture

```text
monitoring/
├── mta.yaml · Dockerfile · Containerfile · k8s/
├── approuter/            xs-app.json · xs-security.json · default-env.json (local, git-ignored)
├── frontend/             Component.js · manifest.json · view/ · controller/ · fragment/ · model/ · i18n/ · localService/ · test/
└── backend/
    ├── dub.sdl · config/default.json · tests/
    └── source/neko/monitoring/
        ├── domain/          entities · types · enumerations · services · exceptions   (framework free)
        ├── ports/           usecases (driving) · repositories · storages · gateways  (driven)
        ├── application/     usecases · services (bootstrap) · dtos
        ├── persistence/     repositories · storages · mappers · records
        ├── infrastructure/  configuration · security · logging · clients · workers · container
        └── presentation/    http (REST) · odata (v4) · web (static Fiori app)
```

Dependencies point inwards: presentation → ports/application → domain; persistence and
infrastructure implement the driven ports. `infrastructure/container.d` is the only place that
knows concrete classes. Details and diagrams: [uml.md](uml.md).

## Quick start (local)

```bash
cd backend
MON_ADMIN_PASSWORD=change-me-1 dub run
# → http://localhost:8093/index.html   (sign in as admin / change-me-1)
```

Without `MON_ADMIN_PASSWORD` a random initial password is generated and printed once.
Without `MON_JWT_SECRET` tokens are signed with a random key and become invalid on restart.

### Calling the API

```bash
API=http://localhost:8093/api/v1
TOKEN=$(curl -s -H 'Content-Type: application/json' \
  -d '{"userName":"admin","password":"change-me-1"}' $API/auth/login | jq -r .access_token)
AUTH="Authorization: Bearer $TOKEN"

# register a resource and an alert rule
RID=$(curl -s -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"name":"shop","resourceType":"javaApplication","url":"https://shop.example.com"}' $API/resources | jq -r .id)
curl -s -H "$AUTH" -H 'Content-Type: application/json' \
  -d '{"name":"CPU high","metricName":"cpu.usage","warningThreshold":70,"criticalThreshold":90}' $API/alert-rules

# push metrics (an agent user with role "agent" is enough)
curl -s -H "$AUTH" -H 'Content-Type: application/json' \
  -d "[{\"resourceId\":\"$RID\",\"name\":\"cpu.usage\",\"value\":93.5}]" $API/metrics/batch

# active health check, run it now
CID=$(curl -s -H "$AUTH" -H 'Content-Type: application/json' \
  -d "{\"name\":\"health\",\"resourceId\":\"$RID\",\"checkType\":\"customHttp\",\"url\":\"https://shop.example.com/health\",\"expectedResponseContains\":\"UP\"}" \
  $API/checks | jq -r .id)
curl -s -H "$AUTH" -X POST $API/checks/$CID/run

curl -s -H "$AUTH" "$API/alerts?state=active"
curl -s -H "$AUTH" "http://localhost:8093/odata/v4/monitoring/Metrics?\$filter=name eq 'cpu.usage'&\$top=10&\$count=true"
```

## REST API (`/api/v1`)

Errors use `{"error": {"code", "message", "details"?}}` with 400 / 401 / 403 / 404 / 409 / 429.
Lists return `{"value": [...], "count": n}`.

| Method | Path | Scope | Description |
|---|---|---|---|
| POST | `/auth/login` | public | `{userName, password, tenantId?}` → `access_token`, `refresh_token`, `user` |
| POST | `/auth/token` | public | OAuth 2.0 `grant_type=password\|refresh_token` (form or JSON) |
| POST | `/auth/refresh` | public | `{refreshToken}` → new token pair (rotation) |
| POST | `/auth/logout` | optional | `{refreshToken?, everywhere?}` |
| GET | `/auth/me` · POST `/auth/password` | any | current user · change own password |
| GET | `/auth/config` | public | auth mode, XSUAA flag |
| CRUD | `/users` | Admin | user administration (`roles`, `isActive`, `unlock`, password reset) |
| CRUD | `/resources` | Read / Write | monitored resources (DELETE cascades checks, results, alerts, data points) |
| GET | `/resources/{id}/overview` | Read | resource + checks + latest metrics + active alerts + rules |
| CRUD | `/metric-definitions` | Read / Write | metric definitions |
| POST | `/metrics` · `/metrics/batch` | Ingest | push one point · `[...]` or `{"metrics": [...]}` → `{accepted, rejected, errors[]}` |
| GET | `/metrics?resourceId&name&from&to&top&skip&order` | Read | query data points (newest first) |
| GET | `/metrics/summary?resourceId&name&from&to` · `/metrics/latest?resourceId` | Read | window summary · latest per series |
| CRUD | `/checks` | Read / Write | health checks |
| POST | `/checks/{id}/results` | Ingest | agent result `{status?, value, message, responseTimeMs, httpStatusCode}` |
| GET | `/checks/{id}/results?top` · `/check-results?top` | Read | result history |
| POST | `/checks/{id}/run` | Write | probe now (`availability`, `customHttp`) |
| CRUD | `/alert-rules` · `/channels` | Read / Write | alert rules · notification channels |
| GET | `/alerts?state=active\|open\|acknowledged\|resolved&severity&resourceId&source` | Read | alerts |
| POST | `/alerts/{id}/acknowledge` · `/alerts/{id}/resolve` · `/alerts/evaluate` | Write | alert lifecycle · evaluate all rules now |
| GET | `/dashboard` (alias `/overview`) | Read | KPIs, resource health, recent alerts |
| GET | `/meta/enums` · `/health` | public | allowed enumeration values · liveness |
| POST | `/admin/retention` | Admin | run retention for the caller's tenant |

PUT and PATCH both merge the body onto the stored object. Server-maintained fields
(`health`, `lastStatus`, `lastRunAt`, `lastError`, …) are ignored on write.

### OData v4 (`/odata/v4/monitoring`)

Read-only service for SAP Fiori: `$metadata`, entity sets `MonitoredResources`, `MetricDefinitions`,
`Metrics`, `HealthChecks`, `HealthCheckResults`, `AlertRules`, `Alerts`, `NotificationChannels`;
`$filter` (`eq ne gt ge lt le`, `contains/startswith/endswith`, `and`), `$orderby`, `$top` (≤ 1000),
`$skip`, `$count`, `$select`, `/$count`, `('<key>')`. For `Metrics`, filters on `resourceId`, `name`
and `timestamp` and `$orderby=timestamp` are pushed down to the store. `IEEE754Compatible=true`
returns Int64 as strings.

## Configuration

Precedence: compiled defaults → `backend/config/default.json` (or `MON_CONFIG_FILE`) →
environment variables → `VCAP_SERVICES` (user-provided service `monitoring-config`, and the bound `xsuaa`).

| Key (`default.json`) | Environment | Default | Meaning |
|---|---|---|---|
| `port` / `host` | `MON_PORT` (`PORT`) / `MON_HOST` | 8093 / 0.0.0.0 | listener |
| `storage` / `dataDir` | `MON_STORAGE` / `MON_DATA_DIR` | file / data | `file` = JSON snapshots, `memory` = volatile |
| `snapshotIntervalSeconds` | `MON_SNAPSHOT_INTERVAL` | 15 | flush dirty collections |
| `frontendDir` | `MON_FRONTEND_DIR` | ../frontend | serve the Fiori app locally (`""` = off) |
| `corsOrigins` | `MON_CORS_ORIGINS` | http://localhost:8080 | allowed origins (comma separated) |
| `maxMetricPointsPerTenant` | `MON_MAX_METRIC_POINTS` | 200000 | ring buffer per tenant |
| `maxResultsPerCheck` | `MON_MAX_RESULTS_PER_CHECK` | 500 | result history per check |
| `maxBatchSize` | `MON_MAX_BATCH_SIZE` | 1000 | points per batch |
| `metricRetentionDays` · `checkResultRetentionDays` · `alertRetentionDays` | `MON_METRIC_RETENTION_DAYS` · `MON_CHECK_RESULT_RETENTION_DAYS` · `MON_ALERT_RETENTION_DAYS` | 7 · 7 · 30 | retention |
| `retentionIntervalMinutes` | `MON_RETENTION_INTERVAL` | 60 | retention run (0 = off) |
| `evaluationIntervalSeconds` | `MON_EVALUATION_INTERVAL` | 60 | periodic rule evaluation (0 = only on push) |
| `probeIntervalSeconds` · `probeTimeoutSeconds` | `MON_PROBE_INTERVAL` · `MON_PROBE_TIMEOUT` | 10 · 10 | probe scheduler tick (0 = no active probes) · HTTP timeout |
| `probeAllowedHosts` | `MON_PROBE_ALLOWED_HOSTS` | *(any)* | host allowlist for probes (recommended in production) |
| `authMode` | `MON_AUTH_MODE` | jwt | `none` = development only (every request is admin of `X-Tenant-Id`) |
| `jwtSecret` | `MON_JWT_SECRET` | *(random)* | HS256 key, ≥ 32 characters — **set it in production** |
| `jwtIssuer` / `jwtAudience` | `MON_JWT_ISSUER` / `MON_JWT_AUDIENCE` | neko-monitoring | token claims |
| `accessTokenTtlSeconds` / `refreshTokenTtlSeconds` | `MON_ACCESS_TOKEN_TTL` / `MON_REFRESH_TOKEN_TTL` | 900 / 28800 | token lifetimes |
| `passwordIterations` | `MON_PASSWORD_ITERATIONS` | 210000 | PBKDF2 rounds |
| `adminUser` / `adminPassword` | `MON_ADMIN_USER` / `MON_ADMIN_PASSWORD` | admin / *(generated)* | initial administrator of the default tenant |
| `xsuaaEnabled`, `xsuaaVerificationKey` | `MON_XSUAA_ENABLED`, `MON_XSUAA_VERIFICATION_KEY` | from `VCAP_SERVICES` | accept XSUAA tokens |

The service refuses to start on invalid settings (e.g. a `jwtSecret` shorter than 32 characters).

## Build & test

```bash
cd backend
dub build                        # → build/neko-monitoring-service
dub test --config=unittest       # unit tests of all modules + tests/integration.d
```

Frontend: `cd frontend && npm install && npm start` (UI5 tooling, `ui5 serve`), unit tests
`test/unit/unitTests.qunit.html` (formatter, session), OPA5 login journey
`test/integration/opaTests.qunit.html` (needs the backend at the same origin, e.g.
`http://localhost:8093/test/integration/opaTests.qunit.html?password=…`).

## Deployment

### SAP BTP Cloud Foundry

```bash
mbt build && cf deploy mta_archives/neko-monitoring_2.0.0.mtar
cf update-user-provided-service monitoring-config -p '{"jwtSecret":"<≥32 random chars>","adminPassword":"<initial>"}'
```

The approuter authenticates users with XSUAA and forwards the token; assign the role
collections *NEKO Monitoring Viewer / Operator / Administrator*. Agents use the XSUAA
client-credentials grant (authority `$XSAPPNAME.Ingest`) or a local `agent` user.

### Container / Kubernetes

```bash
docker build -t neko-platform/cloud-monitoring:2.0.0 .     # or: podman build -f Containerfile …
kubectl create secret generic cloud-monitoring-secrets \
  --from-literal=MON_JWT_SECRET="$(openssl rand -base64 48)" \
  --from-literal=MON_ADMIN_PASSWORD='<initial admin password>'
kubectl apply -f k8s/
```

State is held in memory and snapshotted to the data volume — run **one replica**.

## Security notes

- Tokens: only `HS256` (local) and `RS256` (XSUAA) are accepted — no `alg: none`, constant-time
  signature check, `exp`/`nbf` (30 s skew), `iss` and `aud` validated. Tokens of disabled or deleted
  users stop working immediately; refresh tokens are stored only as SHA-256 hashes.
- The UI keeps tokens in `sessionStorage` (per tab), never `localStorage`, and sends the approuter CSRF token.
- **Active probes make outbound HTTP requests to URLs configured by users with the Write scope.**
  Restrict them with `probeAllowedHosts` in production to prevent server-side request forgery
  against internal endpoints (e.g. cloud metadata services). Probe bodies are read up to 64 KiB.
- Webhook secrets are write-only (masked as `********`); webhook payloads are signed (`X-Signature: sha256=…`).
- Security headers on every response; CORS only for configured origins.

## Migration from 1.x

The 1.x layout (`source/uim/platform/monitoring/`, depending on the removed `uim-platform:service`
sub-package — it no longer built) is archived in `.legacy/monitoring-legacy-20261125.tar.gz`.
Breaking changes: all endpoints require a bearer token; acknowledge / resolve moved to
`POST /alerts/{id}/acknowledge|resolve`; check results to `POST /checks/{id}/results`;
`/dashboard` returns the new `DashboardDto`; the `onPremise` channel type was replaced by `slack`;
`customUrl` of health checks was merged into `url`; alert-rule thresholds are enabled explicitly
(`warningEnabled`, `criticalEnabled`) so that `0` is a valid threshold; enumerations serialize as strings.

## License

Apache-2.0 — © 2018-2026 Ozan Nurettin Süel (UI Manufaktur).
