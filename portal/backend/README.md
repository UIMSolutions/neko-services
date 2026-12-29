# UIM Portal service (backend)

D / vibe.d 0.10.7 service with a server-rendered **tabler.io + htmx** web interface, a JSON **REST API**,
**role and right management**, a **file storage**, and an interface in **English and German**.
Clean hexagonal architecture under `source/uim/platform/portal/`.

## Portal bookmark

GET `/apps/portals` and `/apps/portals/` redirect to the dashboard at `/`. The dashboard keeps its existing login and permission checks. Query parameters are discarded. The bookmark does not enable forum, blog or poll features.

After building the application, run `python3 tests/entry_links.py` from `portal/backend` to check the redirects and login boundary with an isolated in-memory server.

## Quick start

Run these commands from `portal/backend/`, not `portal/`. The parent directory contains the older design-time implementation, whose service namespace migration is incomplete. This standalone package depends only on vibe.d and does not require the restored local `neko-services:service` library or the UIM aggregates.

```bash
dub build                                   # → build/uim-portal-service
PORTAL_ADMIN_PASSWORD='change-me-123' ./build/uim-portal-service
# open http://127.0.0.1:8090  (user: admin)
dub test                                    # unit + use-case tests
```

Without `PORTAL_ADMIN_PASSWORD`, the first start creates `admin` with a random password and logs it once.

## Features

| Area | What it does |
|---|---|
| Shell | Collapsible **left navigation** (full ↔ icon rail) and collapsible **right context panel** (user, roles, quick actions, storage, recent files, help). The state is kept in `localStorage` and survives htmx navigation. On screens < 992 px both become drawers with a backdrop. Shortcuts: `[` / `]`, `Esc` closes the drawers. |
| Roles & rights | 12 rights (`sites.read`, `files.write`, `roles.write`, …) edited in a rights matrix. A user gets the union of the rights of all their roles. The defaults are *Administrator* (system role, always all rights), *Editor* and *Viewer*. |
| Guards | Nobody can grant a right, or assign a role, that they don't hold themselves. The last active user with `roles.write` and `users.write` cannot be demoted, deactivated or deleted. Roles that are still assigned cannot be deleted. |
| File storage | Uploads (multipart) with virtual folders, SHA-256 checksums, a size limit, sanitized names and an owner. Contents live in a blob storage port: file system (`dataDir/blobs/ab/<id>`) or memory. Downloads are always sent as `attachment` with `nosniff` and a CSP sandbox. |
| i18n | `data/i18n/en.json` and `de.json` are embedded at compile time; a unit test checks the two catalogs have the same keys. The language comes from the EN/DE switch (cookie), then the user preference, then `Accept-Language`, then `defaultLocale`. Dates and sizes are formatted per locale. |
| Security | PBKDF2-HMAC-SHA256 password hashes (210 000 iterations), a new session id at login, CSRF tokens on every form, SameSite=Strict session cookie, CSP / X-Frame-Options / nosniff headers, local-only redirect targets, HS256 JWT for REST, optional HTTPS. |

## Configuration

Precedence: defaults in `AppConfig` → `config/default.json` (or `PORTAL_CONFIG`) → environment.
Every field `fooBar` can be set as `PORTAL_FOO_BAR`.

| Field | Default | Meaning |
|---|---|---|
| `host` / `port` | `127.0.0.1` / `8090` | bind address |
| `storage` | `file` | `file` (JSON collections + blobs under `dataDir`) or `memory` |
| `dataDir` | `data/runtime` | runtime data |
| `maxUploadMB` | `25` | upload limit |
| `defaultLocale` | `en` | `en` or `de` |
| `jwtSecret` / `jwtTtlMinutes` | random / `60` | REST tokens. Set a fixed secret so tokens survive restarts. |
| `adminUser` / `adminPassword` | `admin` / random | first administrator (empty portal only) |
| `tlsCertFile` / `tlsKeyFile` | – | both set = HTTPS |
| `logLevel` | `info` | trace, debug, info, warn, error |

## REST API (`/api/v1`)

```bash
TOKEN=$(curl -s -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"…"}' localhost:8090/api/v1/auth/token | jq -r .access_token)
curl -H "Authorization: Bearer $TOKEN" localhost:8090/api/v1/me
curl -H "Authorization: Bearer $TOKEN" -F file=@report.pdf -F folder=docs localhost:8090/api/v1/files
```

| Resource | Endpoints |
|---|---|
| auth | `POST /auth/token`, `GET /me`, `GET /rights` |
| sites | `GET,POST /sites`, `GET,PUT,DELETE /sites/:id`, `POST /sites/:id/publish`, `/unpublish` |
| roles | `GET,POST /roles`, `GET,PUT,DELETE /roles/:id` |
| users | `GET,POST /users`, `GET,PUT,DELETE /users/:id` (never returns password hashes) |
| files | `GET /files?folder=`, `POST /files` (multipart `file`, `folder`), `GET /files/:id`, `GET /files/:id/content`, `DELETE /files/:id` |

Errors look like `{"error":{"code":403,"message":"missing right sites.write"}}`. `GET /health` reports the status and request metrics.

## Layout

```
config/        default.json
data/i18n/     en.json, de.json (embedded)
docs/          naf.md, uml.md
public/        portal.css, portal.js, favicon.svg  (served at /static)
views/         Diet templates (layout, sidebars, pages)
tests/         runner.d, usecases_test.d
legacy/        earlier, incomplete port (not built), kept for reference
source/app.d   composition root
source/uim/platform/portal/
  domain/          entities (Site, Role, User, StoredFile), types (typed ids), enumerations (Right, Locale,
                   SiteStatus), services (effectiveRights, keepsAnAdministrator, validators), exceptions
  ports/           usecases (IAuthenticate, IManage*), repositories (IRepository), storages (IBlobStorage),
                   services (IPasswordHasher)
  application/     usecases (rights checks live here), services (bootstrap), dtos (Principal, inputs)
  infrastructure/  configuration, security (PBKDF2, JWT, secure random), logging, monitoring, container
  persistence/     repositories (memory, JSON file), storages (memory, file-system blobs), mappers, records
  presentation/    web (controller, i18n, page model, formatting), rest (api), http (health, headers)
```

See [docs/naf.md](docs/naf.md) and [docs/uml.md](docs/uml.md).
