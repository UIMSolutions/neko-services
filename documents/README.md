# NEKO Document Management Service 2.0

Repositories, folder trees and versioned documents with check-out / check-in,
sharing, fine-grained permissions and a SAP Fiori 3 user interface.

* **Backend**: D + vibe.d 0.10 (self-contained, no other runtime dependency), clean / hexagonal architecture
* **APIs**: REST `/api/v1` (read + write, binary up- and download) and read-only OData v4 `/odata/v4/documents`
* **Security**: local login with JWT (HS256 access token + rotating refresh token), or SAP XSUAA single sign-on via the approuter (RS256)
* **Frontend**: OpenUI5 1.120 / Fiori 3 (`sap_fiori_3`), login page, browse / search / favorites / shares / repositories / users, document object page
* **Deployment**: local binary, container, Kubernetes, or SAP BTP Cloud Foundry (`mta.yaml`: backend + approuter + XSUAA)

Companion documents: [uml.md](uml.md) (diagrams) · [nafv4.md](nafv4.md) (NAF v4 architecture description).

---

## 1. Quick start

```bash
cd backend
dub build                                    # → build/neko-documents-service
DMS_ADMIN_PASSWORD='change-me-1' \
DMS_JWT_SECRET="$(openssl rand -base64 48)" \
./build/neko-documents-service
```

Open <http://localhost:8094/index.html> and sign in as `admin` with the password above.
On first start the service creates the user `admin` and a repository named **Documents**.
If `DMS_ADMIN_PASSWORD` is not set, a random password is generated and printed **once** in the log.

```bash
dub test --config=unittest                   # unit tests of all modules + integration tests
```

Frontend only (against a running backend): `cd frontend && npm install && npm start`
(add `http://localhost:8080` to `corsOrigins`, which `config/default.json` already does).

---

## 2. Features

| Area | What it does |
| --- | --- |
| **Repositories** | Top-level containers with an upload policy (maximum file size, allowed extensions) and a status: `active`, `inactive` (read only), `archived` (read only) |
| **Folders** | Unlimited nesting with materialized paths. Rename and move keep every descendant path in sync, and moves into a folder's own subtree are rejected. Delete needs `recursive=true` when the folder is not empty |
| **Documents** | `file` (binary content), `link` (URL) or `reference`. Description, tags, key/value properties. Names are unique per folder, ignoring case |
| **Content & versions** | Raw-body upload and streaming download. SHA-256 checksums. Major/minor numbering (`1.0`, `1.1`, `2.0`). Identical re-uploads create no new version. Any old version can be downloaded or restored as a new version |
| **Check-out / check-in** | Exclusive lock per user: others cannot upload, edit, move or delete. Check-in can carry the new content. Admins can break a lock |
| **Archive** | Archived documents are read only and hidden from listings unless searched for or filtered by status |
| **Search** | Full text over name, description and tags. Filters: repository, folder (optionally recursive), status, tag, "checked out by me". Sorting and paging |
| **Permissions** | Grants (`read` < `write` < `admin` < `owner`) for a user on a repository, folder or document, inherited downwards. Creators own what they create |
| **Shares** | *Internal*: grants a tenant user a level on a document. *External / public*: read-only download links with a random token, an enforced expiry (default and maximum 30 days), an access counter, and revocation |
| **Favorites** | Personal bookmarks of repositories, folders and documents. They disappear with their target |
| **Dashboard** | Counts, storage used, documents per status, recently changed documents, my check-outs |
| **Users** | Local users with roles `viewer`, `editor`, `admin`; account lock after 5 failed logins; password policy |
| **Multi-tenancy** | Every aggregate is partitioned by tenant (`zid` claim). No call can reach another tenant's data |

---

## 3. Architecture

```text
services/documents/
├── backend/                     D / vibe.d service (hexagonal architecture)
│   ├── config/default.json      defaults (overridden by env and VCAP_SERVICES)
│   ├── source/app.d             composition of HTTP adapters, server start
│   ├── source/neko/documents/
│   │   ├── domain/              entities, value objects, enumerations, rules (no framework imports)
│   │   │   ├── entities/        Repository, Folder, Document, DocumentVersion, Share, Permission, Favorite, User, RefreshToken
│   │   │   ├── types/           typed ids, time, DocumentQuery, VersionNumber, Page
│   │   │   ├── enumerations/    statuses, PermissionLevel, ShareType, UserRole, Scope
│   │   │   ├── services/        AccessPolicy, PermissionResolver, naming, validators, PasswordPolicy
│   │   │   └── exceptions/      Validation / NotFound / Conflict / Authentication / AccessDenied
│   │   ├── ports/               repositories (driven), storages (snapshots, content), gateways (tokens, hashing), usecases (driving)
│   │   ├── application/         dtos, services (AccessContext, Cascade, Bootstrap), use cases
│   │   ├── persistence/         in-memory repositories, JSON snapshot + content stores (memory / file)
│   │   ├── infrastructure/      configuration, security (JWT HS256, XSUAA RS256, PBKDF2), logging, workers, container
│   │   └── presentation/        http (REST controllers, auth, CORS, errors), odata (v4, $metadata), web (static Fiori app)
│   └── tests/                   integration tests of the wired use cases
├── frontend/                    OpenUI5 / Fiori 3 app (views, controllers, model/session.js, i18n en/de, QUnit + OPA5)
├── approuter/                   SAP approuter: XSUAA login, routes, CSRF
├── mta.yaml                     Cloud Foundry deployment (backend + approuter + xsuaa + documents-config)
├── Containerfile / Dockerfile   multi-stage image (ldc build → ubuntu runtime)
└── k8s/                         Deployment (1 replica + PVC), Service, ConfigMap
```

Dependencies point inwards only: presentation → ports (use case interfaces) → application → domain.
Persistence and infrastructure implement the driven ports and are wired in
`infrastructure/container.d`. Every use case receives the authenticated `Principal`.
Authorization is resolved per call by an `AccessContext`, which loads permission
grants and the folder tree once per call.

### Effective permission

```text
effective = max( baseline from token scopes   (Read → read, Write → write, Admin → owner),
                 owner if the caller created the resource or one of its ancestors,
                 explicit grants on the resource and every ancestor folder / repository,
                 active internal shares of the document )
```

Grants can only **raise** access. Resources the caller cannot read answer **404**, so
the service does not reveal that they exist. Missing levels for an action answer **403**.

| Action | Required level |
| --- | --- |
| browse, read metadata, download | `read` |
| create folders / documents, upload, check out / in, edit, move, archive | `write` |
| delete document / folder, manage shares and permissions, change repository | `admin` |
| delete repository, grant `owner` | `owner` |
| create repositories, manage users | scope `Admin` |

---

## 4. REST API (`/api/v1`)

All endpoints except health, metadata, login and public share links need
`Authorization: Bearer <access token>`. Errors use the OData error format
`{"error": {"code", "message", "details"?}}` with HTTP 400 / 401 / 403 / 404 / 409 / 413 / 429.

| Method | Path | Purpose |
| --- | --- | --- |
| POST | `/auth/login` | `{userName, password, tenantId?}` → `access_token`, `refresh_token`, `expires_in`, `user` |
| POST | `/auth/token` | OAuth 2.0 token endpoint (`grant_type=password` / `refresh_token`) |
| POST | `/auth/refresh` | `{refreshToken}` → new token pair (rotation; reuse of an old token revokes all of the user's sessions) |
| POST | `/auth/logout` | `{refreshToken?, everywhere?}` |
| GET | `/auth/me` · `/auth/config` | current user · auth mode (public) |
| POST | `/auth/password` | `{currentPassword, newPassword}` |
| CRUD | `/users` | user administration (scope Admin) |
| GET/POST | `/repositories` | list / create |
| GET/PUT/PATCH/DELETE | `/repositories/:id[?force=true]` | read / change / delete (with contents) |
| POST | `/repositories/:id/{activate,deactivate,archive}` | status |
| GET | `/browse?repositoryId=&folderId=` | folder contents + breadcrumbs + caller's permission |
| GET/POST | `/folders[?repositoryId=&parentFolderId=&all=true]` | list / create |
| GET/PUT/PATCH/DELETE | `/folders/:id[?recursive=true]` | read / rename / delete |
| POST | `/folders/:id/move` | `{parentFolderId}` |
| GET | `/documents?q=&repositoryId=&folderId=&recursive=&status=&tag=&checkedOutBy=me&includeArchived=&orderBy=-updatedAt&top=&skip=` | search → `{value, count}` |
| POST | `/documents` | metadata only (draft, link, reference) |
| POST | `/documents/upload?repositoryId=&folderId=&fileName=&description=` | **raw body** → new document, version 1.0 |
| GET/PUT/PATCH/DELETE | `/documents/:id` | read / change metadata / delete |
| POST | `/documents/:id/{move,archive,unarchive,checkout,cancel-checkout}` | lifecycle |
| POST | `/documents/:id/checkin[?fileName=&major=&comment=]` | optional raw body = new version, releases the lock |
| PUT/POST | `/documents/:id/content?fileName=&major=&comment=` | raw body = new version |
| GET | `/documents/:id/content[?version=&inline=true]` | download (current or given version) |
| GET | `/documents/:id/versions` | version history (newest first) |
| GET | `/documents/:id/versions/:versionId/content` | download a version |
| POST | `/documents/:id/versions/:versionId/restore` | `{comment?}` → new current version |
| GET/POST | `/shares[?documentId=]` | list / create (the link `token` + `url` are returned **once**) |
| POST/DELETE | `/shares/:id/revoke` · `/shares/:id` | revoke / delete |
| GET | `/public/shares/:token[/content]` | anonymous link access (rate limited) |
| GET/POST | `/permissions[?resourceType=&resourceId=]` | list / grant (upsert) |
| DELETE | `/permissions/:id` | revoke |
| GET | `/permissions/effective?resourceType=&resourceId=` | caller's effective level |
| GET/POST/DELETE | `/favorites[/:id]` | personal bookmarks |
| GET | `/dashboard` · `/health` · `/meta/enums` · `/meta/limits` | KPIs · liveness · value helps · limits |

```bash
TOKEN=$(curl -s -X POST localhost:8094/api/v1/auth/login -H 'Content-Type: application/json' \
  -d '{"userName":"admin","password":"change-me-1"}' | jq -r .access_token)
REPO=$(curl -s localhost:8094/api/v1/repositories -H "Authorization: Bearer $TOKEN" | jq -r '.value[0].id')
curl -s -X POST "localhost:8094/api/v1/documents/upload?repositoryId=$REPO&fileName=offer.pdf" \
  -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/pdf' --data-binary @offer.pdf
```

Downloads are always sent with `Content-Security-Policy: sandbox` and as `attachment`.
Only PDF, raster images and plain text may be shown `inline`, so uploaded HTML or SVG can never run in the app's origin.

### OData v4 (`/odata/v4/documents`)

Read-only entity sets `Repositories`, `Folders`, `Documents`, `DocumentVersions`, `Shares`,
`Permissions`, `Favorites`, filtered by the caller's permissions. Supported: `$metadata`, `$filter`
(`eq ne gt ge lt le`, `contains/startswith/endswith`, `and`), `$orderby`, `$top`, `$skip`, `$count`,
`$select`, `/$count`, key access `Documents('<id>')`, `IEEE754Compatible=true`.

---

## 5. Configuration

Precedence: compiled defaults → `config/default.json` (or `DMS_CONFIG_FILE`) → environment →
`VCAP_SERVICES` (user-provided service `documents-config`, bound `xsuaa`). The service refuses to start
with an unsafe configuration (for example a JWT secret shorter than 32 characters).

| Variable | Key | Default | Meaning |
| --- | --- | --- | --- |
| `DMS_HOST` / `DMS_PORT` (`PORT`) | `host` / `port` | `0.0.0.0` / `8094` | listener |
| `DMS_STORAGE` | `storage` | `file` | `file` (JSON snapshots + content files) or `memory` |
| `DMS_DATA_DIR` / `DMS_CONTENT_DIR` | `dataDir` / `contentDir` | `data` / `<dataDir>/content` | persistence locations |
| `DMS_SNAPSHOT_INTERVAL` | `snapshotIntervalSeconds` | `10` | metadata flush interval (also flushed on shutdown) |
| `DMS_DEFAULT_TENANT` | `defaultTenant` | `default` | tenant for local logins without tenant |
| `DMS_DEFAULT_REPOSITORY` | `defaultRepository` | `Documents` | repository created on first start (`""` = none) |
| `DMS_MAX_UPLOAD_BYTES` | `maxUploadBytes` | `104857600` | service-wide upload limit (repositories can only lower it) |
| `DMS_LINK_SHARES` / `DMS_MAX_LINK_SHARE_DAYS` | `linkSharesEnabled` / `maxLinkShareDays` | `true` / `30` | external / public links |
| `DMS_MAINTENANCE_INTERVAL` | `maintenanceIntervalMinutes` | `30` | expire shares, purge refresh tokens |
| `DMS_AUTH_MODE` | `authMode` | `jwt` | `none` = development only (every request is an admin) |
| `DMS_JWT_SECRET` | `jwtSecret` | random | HS256 key, ≥ 32 characters. **Set it in production**, or tokens die on restart |
| `DMS_ACCESS_TOKEN_TTL` / `DMS_REFRESH_TOKEN_TTL` | | `900` / `28800` s | token lifetimes |
| `DMS_ADMIN_USER` / `DMS_ADMIN_PASSWORD` | | `admin` / generated | initial administrator |
| `DMS_PASSWORD_ITERATIONS` | `passwordIterations` | `210000` | PBKDF2-SHA256 iterations |
| `DMS_XSUAA_ENABLED` / `DMS_XSUAA_VERIFICATION_KEY` | | from `VCAP_SERVICES` | accept XSUAA tokens |
| `DMS_FRONTEND_DIR` | `frontendDir` | `../frontend` | serve the Fiori app (`""` = off) |
| `DMS_CORS_ORIGINS` | `corsOrigins` | `http://localhost:8080` | allowed CORS origins |

---

## 6. Deployment

| Target | How |
| --- | --- |
| Container | `podman build -t neko-platform/documents:2.0.0 -f Containerfile .` and run with `-v docs-data:/app/data -e DMS_JWT_SECRET=… -e DMS_ADMIN_PASSWORD=… -p 8094:8094` |
| Kubernetes | `kubectl create secret generic documents-secrets --from-literal=DMS_JWT_SECRET=… --from-literal=DMS_ADMIN_PASSWORD=…`, then `kubectl apply -f k8s/` |
| SAP BTP CF | `mbt build && cf deploy mta_archives/neko-documents_2.0.0.mtar`; supply `jwtSecret` / `adminPassword` to `documents-config` via an MTA extension, never in `mta.yaml` |

The store is in-memory with file snapshots, so run **exactly one replica** with a persistent volume
(`Recreate` strategy in `k8s/deployment.yaml`). On Cloud Foundry the container disk is ephemeral.
Attach persistent storage before using it for real documents.

---

## 7. Changes compared to 1.x

* The old code depended on a removed `uim-framework` / `uim-platform` package and could not build. 2.0 depends only on vibe.d.
* Fixed defects: infinite recursion in `findByFolder` / `findByStatus`, inverted logic in `grantPermission`, `updateDocument` zeroing `fileSize`, folder moves that created cycles and stale descendant paths, unenforced access checks.
* Identity now comes from a verified JWT instead of the trusted `X-User-Id` header.
* New: real content storage, major/minor versions, check-in with content, restore, upload policies, link shares with tokens, inherited permissions, favorites per user, dashboard, OData v4, Fiori 3 UI, approuter / MTA / container / k8s.
* The pre-2.0 sources are archived in `.legacy/documents-legacy-20261126.tar.gz` (git-ignored).

## License

Apache 2.0, see the repository root.
