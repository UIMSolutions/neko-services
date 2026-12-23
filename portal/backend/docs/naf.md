# UIM Portal: NAF v4 description

## C1 Concepts: capabilities
| Capability | Description |
|---|---|
| Portal site management | Create, change, publish, unpublish and delete portal sites |
| Document & media storage | Upload, organize (folders), download and delete files with integrity checksums |
| Access governance | Define roles as bundles of rights and assign them to users, with privilege-escalation and lock-out guards |
| Identity & session | Password login (web session), bearer tokens (REST), personal profile |
| Multilingual operation | The whole interface in English and German, per user and per browser |

## S1 Service taxonomy
- **Web UI service**: tabler.io/htmx pages at `/`
- **Portal REST service**: `/api/v1` (JSON, Bearer JWT)
- **Health service**: `/health`

## L1 Node types
| Node | Role |
|---|---|
| Browser | Renders the server pages. tabler.io, Tabler Icons and htmx come from jsDelivr. |
| Portal service node | One vibe.d process (event loop): web, REST and health adapters, use cases |
| Data volume | `dataDir`: `sites.json`, `roles.json`, `users.json`, `files.json`, `blobs/` |

## L4 Logical activities (main flows)
1. **Sign in**: credentials → `IAuthenticate.login` → new session (CSRF token) → language cookie from the user preference.
2. **Change rights**: role form → `IManageRoles.update` → check the caller holds every newly granted right → check an administrator remains → persist.
3. **Upload a file**: multipart → `IManageFiles.upload` (`files.write`) → sanitize the name and folder, check the size → SHA-256 → blob storage → metadata repository.

## P4 Resource structure
`presentation → application (+ ports) → domain`. `persistence` and `infrastructure` implement the driven ports and are wired only in `infrastructure/container.d`.

## Sv-like: security constraints
- Rights are enforced in the use cases, not in the UI. The UI only hides what can't be used.
- Passwords are stored as PBKDF2-SHA256 with a 16-byte salt. Comparisons run in constant time.
- Web: SameSite=Strict, HttpOnly session cookie, CSRF tokens, CSP without inline scripts, X-Frame-Options DENY.
- Blob keys are ids made of hex digits and `-` only, so paths cannot escape the storage directory.

## A Architecture metadata
- Language/runtime: D (dmd/ldc), vibe.d 0.10.7, diet-ng
- Version: 2026-12, owner: UIM Solutions
