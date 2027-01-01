# Architecture description (NAF v4)

Only the views that say something about this system. Diagrams of components and classes are in [uml.md](uml.md).

## C1 Capability taxonomy

| Capability | Contains |
|---|---|
| Record | Audit log entries, security events, data accesses, configuration changes; masking and filters per tenant |
| Evaluate | Lists with filters, statistics, OData queries |
| Retain | Retention policies, manual and scheduled removal |
| Move data | Import and export (JSON, YAML, CSV), backup and restore per tenant |
| Control access | Tenants, users, roles, sessions, external tokens |
| Operate | Health checks, graceful shutdown, several storages and deployment targets |

## C2 Enterprise vision

Applications of the platform record security-relevant actions in one place, separately for each tenant, so that auditors
can answer who did what and when. Stakeholders: compliance officers, security analysts, platform operators, developers.

The service does not sign or chain records. Someone with direct access to the database can change them unnoticed.

## S1 Services

| Service | Address | Users |
|---|---|---|
| REST API | `/api/v1` | Applications, command line client, D library |
| OData v4 | `/odata/v4/auditlog/` | Fiori, Excel and other OData clients |
| Web pages | `/` (only `server` and `desktop`) | People |
| Health | `/health`, `/health/live`, `/health/ready` | Kubernetes, Cloud Foundry, monitoring |

## L2 Logical scenario

```mermaid
flowchart LR
    app[Application] -- writes records --> al[Audit log]
    auditor[Auditor] -- searches, exports --> al
    admin[Tenant administrator] -- settings, retention, users, backup --> al
    op[Platform administrator] -- tenants --> al
    idp[Identity provider, optional] -- signed tokens --> al
    al --> db[(Storage)]
```

## L7 Logical data model

Every document is stored under tenant, collection and id.

| Collection | Content |
|---|---|
| `audit_logs` | Main record: time, category, severity, action, outcome, user, object, message |
| `security_events`, `data_access_logs`, `config_change_logs` | Details of a kind, each refers to its `audit_logs` record |
| `retention_policies`, `audit_configs`, `export_jobs` | Settings and jobs of the tenant |
| `users`, `roles` | Access data of the tenant, part of a backup but not of exports |
| `sessions`, `tenants` | Logins and the list of tenants, in neither |

## P1 Resource types

| Target | Program | Storage | Login |
|---|---|---|---|
| Podman, Docker, Kubernetes | `server` or `service` in a container, user 999, read-only file system | SQLite on a volume, or PostgreSQL, MongoDB | Built in, or JWT |
| SAP BTP, Cloud Foundry | The same image behind the approuter | Bound PostgreSQL | XSUAA |
| Flatpak | `desktop` in a sandbox without network | SQLite in the user's directory | None, local user |

## A2 Architecture decisions

| Decision | Reason |
|---|---|
| Storages know only documents (tenant, collection, id, time, JSON) | One small interface for five storages; a new one needs no change in the repositories |
| Guarded ports: `forCaller` wraps all use cases | Web, REST and OData share the same permission and tenant checks |
| The tenant comes only from the login | A request cannot name a foreign tenant |
| The REST interface is a D type that server and client share | The client cannot drift from the server |
| Own small libpq binding, loaded at run time | The published PostgreSQL packages need an older vibe-serialization; programs start without libpq |
| English text is the translation key | A missing translation still shows a readable text |
| `desktop` runs the same pages on a random local port with a one-time address | No second user interface |

## Known limits

- Statistics and OData queries load all records of a tenant into memory.
- `file` and `sqlite` belong to one process.
- The count of wrong passwords is per process.
- Checking a password (scrypt) briefly blocks other requests of the process.
- A restore into MongoDB is not one transaction.
- Behind a proxy the address recorded for a login is that of the proxy, because `X-Forwarded-For` is not evaluated.
