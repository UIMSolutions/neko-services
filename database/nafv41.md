# NAF v4.1 Architecture Description — Database Service (NEKO Database, hdb)

> Description of `neko.services.database` along the viewpoints of the NATO Architecture Framework 4.1. The system is an
> in-memory column database in the style of SAP HANA Cloud: multi-tenant SQL storage with backups, replication, import
> and export, and the cloud functions of a managed database service (instances, workload management, monitoring, advisors,
> calculation views, application bindings, data products, virtual assistant). It runs as a server with a web console, as a
> headless service, as a desktop program, or as a library inside another program.
>
> It is an architecture description for this project, not a certified NAF product. Only views that say something about
> this system are included. Successor of nafv4.md. Diagrams of the classes: [uml.md](uml.md).

---

## 1. Views in this Document

NAF 4.1 arranges viewpoints in a grid: rows are the subjects of concern (concepts, services, logical, physical resources,
architecture foundation), columns the aspects (taxonomy, structure, connectivity, behaviour, information, constraints,
roadmap).

| Viewpoint | Title | Section |
|---|---|---|
| C1, C2, C3 | Capability taxonomy, enterprise vision, capability dependencies | §2 |
| S1, S3, S6 | Service taxonomy, service interfaces, service interactions (contracts) | §3 |
| L1, L3, L4 | Node types, node interactions, logical activities | §4 |
| L2, L5, L7 | Logical scenario (components), logical states, information model | §5 |
| P1, P2, P3 | Resource types, resource structure, resource connectivity (deployment, configuration, storage) | §6 |
| Lr, Pr | Lines of development, configuration management (programs, versions) | §7 |
| A1, A8 | Meta-data definitions, standards | §8 |
| — | Business rules, decisions, quality, traceability | §9 – §12 |

---

## 2. Concepts

### C1 – Capability Taxonomy

```
C0  Managed Column Database
├── C1  Data Management
│   ├── C1.1  SQL storage and query (column store, dictionary + delta merge, joins, grouping, procedures)
│   ├── C1.2  Table storage types (memory, file, JSON, binary, BSON)
│   ├── C1.3  Transactions and durability (statement log, checkpoints)
│   ├── C1.4  Exchangeable storage (memory, file, SQLite, PostgreSQL, MongoDB)
│   └── C1.5  Import and export (JSON, YAML, CSV)
├── C2  Provisioning
│   ├── C2.1  Create / delete instances
│   ├── C2.2  Size and performance class (memory, storage, vCPU ratio, NSE, ECN)
│   └── C2.3  Start / stop instances
├── C3  Availability
│   ├── C3.1  Backup and restore (manual, scheduled, safety backups)
│   ├── C3.2  Backup retention up to 7 months
│   ├── C3.3  Replication between servers
│   └── C3.4  Health checks and orderly end (drain)
├── C4  Load and Performance
│   ├── C4.1  Multicore processing (background merge, parallel statistics)
│   ├── C4.2  Workload management (classes, mappings, limits)
│   └── C4.3  Intelligent advisors (Index, NSE, Partition, Performance Class, ECN)
├── C5  Observability
│   ├── C5.1  Monitoring (metrics, table accesses)
│   ├── C5.2  Tracing (SQL, expensive, errors, violations)
│   ├── C5.3  Issue summaries (root cause, resolution)
│   └── C5.4  Audit, event and application logs
├── C6  Application Development and Integration
│   ├── C6.1  OData v4 exposure of tables and calculation views
│   ├── C6.2  Calculation views (analytic modeling)
│   ├── C6.3  Application bindings (technical users, credentials)
│   └── C6.4  Data products (business data fabric)
├── C7  Security
│   ├── C7.1  Tenants, users, roles, table grants (time-limited)
│   ├── C7.2  Allowed networks, trusted proxies
│   ├── C7.3  Optional entry point with XSUAA on SAP BTP
│   └── C7.4  Protection of the console (same origin, CSP, escaped output)
├── C8  Administration Assistance
│   ├── C8.1  Virtual assistant (single and batch tasks)
│   └── C8.2  Guided assistance
└── C9  Use in Different Settings
    ├── C9.1  Server, headless service, desktop, command line, library
    └── C9.2  Languages: English, German, French, Japanese
```

### C2 – Enterprise Vision

Provide a self-contained, deployable column database that offers the operating model of a managed cloud database —
self-service instances, governed workloads, observability with automated diagnosis and advisors — to the services of
the neko platform, on a developer machine, in containers, on Kubernetes or on SAP BTP Cloud Foundry, without needing
an external database product.

Goals: (G1) one program per role, from one source tree; (G2) every interface sees the same secured core; (G3) every
administrative action is audited; (G4) recommendations are explainable and never applied silently; (G5) technology for storage
and user interface can be replaced without touching business rules; (G6) a single user needs no server and no login.

### C3 – Capability Dependencies

```mermaid
flowchart LR
    C7[C7 Security] --> C1[C1 Data Management]
    C1 --> C3[C3 Availability]
    C1 --> C5[C5 Observability]
    C5 --> C4[C4 Load & Performance]
    C2[C2 Provisioning] --> C1
    C1 --> C6[C6 Development & Integration]
    C4 --> C8[C8 Assistance]
    C5 --> C8
    C3 --> C8
    C2 --> C8
```

Advisors (C4.3) need monitoring data (C5.1/C5.2); the assistant (C8) only orchestrates other capabilities and has
no rights of its own.

---

## 3. Services

### S1 – Service Taxonomy

| ID | Service | Consumers |
|---|---|---|
| S1 | SQL Service | applications, console, CLI, GUI |
| S2 | Table OData Service | applications |
| S3 | Tenant & Access Service | administrators |
| S4 | Backup Service | tenant administrators, schedule worker |
| S5 | Replication Service | replica servers |
| S6 | Instance Service | system administrators |
| S7 | Workload Service | tenant administrators, SQL path (enforcement) |
| S8 | Monitoring & Diagnosis Service | tenant administrators, operators |
| S9 | Advisor Service | tenant and system administrators |
| S10 | Calculation View Service | analysts, applications |
| S11 | Binding Service | application operators |
| S12 | Data Product Service | data engineers |
| S13 | Assistant Service | all authenticated users |
| S14 | Cloud OData Service | applications |
| S15 | Log Service | administrators, auditors |
| S16 | Exchange Service | tenant users, CLI, console |
| S17 | Health Service | platform (Kubernetes, Cloud Foundry, container engine), operators |

### S6 – Service Interactions

| ID | Port (D interface) | Implementation | Contract |
|---|---|---|---|
| S1 | `ISqlUseCase` | `MonitoredDatabases` → `AuditedDatabases` → `TenantDatabases` → `SqlService` | One statement or transaction step; permissions per table |
| S4 | `IBackupUseCase` | `BackupService` | Create, restore, upload, schedule, `updateRetention(0..215)` |
| S6 | `IInstanceUseCase` | `InstanceService` | Instance = tenant + sizing; validated sizing, 404/409 |
| S7 | `IWorkloadUseCase` | `WorkloadService` | Classes and mappings; enforcement in S1 |
| S8 | `IMonitoringUseCase` | `MonitoringService` | Overview, traces, trace settings, table accesses, issue summary |
| S9 | `IAdvisorUseCase`, `IInstanceUseCase.instanceAdvisors` | `AdvisorService`, `InstanceService` | Recommendations; read-only |
| S10 | `ICalcViewUseCase` | `CalcViewService` | Saved after trial run; queries with caller permissions |
| S11 | `IBindingUseCase` | `BindingService` | Technical user + credentials, password once |
| S12 | `IDataProductUseCase` | `DataProductService` over `IDataProductCatalog` | Install/uninstall atomically per product |
| S13 | `IAssistantUseCase` | `AssistantService` | ≤ 10 tasks per message, each audited |
| S14 | — | `CloudODataController` | OData 4.0 CSDL depending on login |
| S16 | `IExchangeUseCase` | `ExchangeService` over `ISqlUseCase` and `IExchangeFormat` | One transaction; rights and tenant of the caller; dry run |
| S17 | `IHealthUseCase` | `HealthService` over `IBlobStore.ping` | live, ready (503 while draining or without storage) |

### S3 – Service Interfaces

| Interface | Protocol | Path / entry |
|---|---|---|
| REST v1 | HTTPS/JSON, Bearer | `/api/v1/*`, cloud: `/api/v1/cloud/instances`, `/workloads`, `/monitoring`, `/advisors`, `/views`, `/bindings`, `/dataproducts`, `/assistant`, `/backups/retention`; `/api/v1/export`, `/api/v1/import` |
| Typed client | D API over REST v1 | `HdbClient` (library), generated from the interfaces of the server |
| Health | HTTP/JSON, no login | `/health`, `/health/live`, `/health/ready` |
| OData v4 (tables) | OData 4.0 | `/odata/v4` |
| OData v4 (cloud) | OData 4.0 | `/odata/v4/cloud` (entity sets, actions, function `IssueSummary()`) |
| Web console | HTML (Diet, Tabler, htmx), cookie | `/admin` |
| Unix socket | HTTP-like framing | `UNIX_SOCKET` path |
| CLI | process | `neko-database-cli` (REST; local SQL shell; Unix socket) |
| Admin client | process | `hdb-admin` (REST) |
| Desktop | process | `neko-database-desktop` (console in a window) |
| Embedded | D API | `HdbDatabase`, `DatabaseHost` |

---

## 4. Logical: Nodes and Activities

### L1 – Node Types and Operating Concept

A system administrator provisions an instance per team or application and sizes it. The tenant administrator binds
applications, installs data products, models calculation views and defines workload classes. Applications use SQL,
REST or OData; analysts use the web console. Operators watch Monitoring, read the automated issue summary and act on
advisor recommendations — directly or through the assistant ("merge delta; checkpoint; summarize issues").
Backups run on a schedule and are retained up to 7 months. A single user runs the desktop program instead, as its only administrator.

### L3 – Node Interactions

```mermaid
flowchart LR
    SA[System administrator] -->|console, CLI, GUI| HDB
    TA[Tenant administrator] -->|console, CLI, GUI| HDB
    AN[Analyst] -->|console, OData| HDB
    APP[Bound application] -->|REST / OData / SQL with binding credentials| HDB
    HDB[(hdb server)] -->|replication pull| SRC[(Source hdb server)]
    DF[Business data fabric share] -->|*.json data products| HDB
    BTP[XSUAA and approuter, optional] --> HDB
    PF[Platform] -->|health checks, SIGTERM| HDB
    HDB -->|one writer| DB[(Storage: files, SQLite, PostgreSQL, MongoDB)]
    LU[Local user] -->|window, no login| DT[(desktop program)]
```

### L4 – Logical Activities

| Activity | Actor | Steps |
|---|---|---|
| A1 Provision instance | System admin | create (name, size, class, admin) → share admin credentials |
| A2 Scale instance | System admin | run Performance Class / ECN advisor → resize / change class / add ECN |
| A3 Bind application | Tenant admin | create binding → store credentials → configure application |
| A4 Model analytics | Analyst / admin | install data product → create calculation view → consume `CV_<name>` |
| A5 Govern workload | Tenant admin | create class → map users/roles → watch violations |
| A6 Diagnose | Operator | Monitoring → trace filter → issue summary → apply resolution |
| A7 Optimize | Operator | run advisors → apply recommendations (merge, partition plan, NSE plan) |
| A8 Protect data | Tenant admin | schedule + retention → manual backup before changes → restore if needed |
| A9 Move data | Tenant user | export → check with dry run → import (all or nothing) |
| A10 Update the service | Operator | SIGTERM → drain → storage closed → start the new version |

---

## 5. Logical: Information and Components

### L7 – Information Model

```mermaid
erDiagram
    TENANT ||--o| INSTANCE : "sized as"
    TENANT ||--o{ USER : has
    TENANT ||--o{ TABLE : owns
    TENANT ||--o{ BACKUP : keeps
    TENANT ||--|| TENANT_CLOUD_STATE : has
    TENANT_CLOUD_STATE ||--o{ WORKLOAD_CLASS : defines
    TENANT_CLOUD_STATE ||--o{ WORKLOAD_MAPPING : defines
    TENANT_CLOUD_STATE ||--o{ CALCULATION_VIEW : defines
    TENANT_CLOUD_STATE ||--o{ SERVICE_BINDING : defines
    TENANT_CLOUD_STATE ||--o{ INSTALLED_PRODUCT : records
    TENANT_CLOUD_STATE ||--|| TRACE_SETTINGS : uses
    WORKLOAD_MAPPING }o--|| WORKLOAD_CLASS : "maps to"
    SERVICE_BINDING ||--|| USER : "technical user"
    CALCULATION_VIEW }o--|{ TABLE : reads
    INSTALLED_PRODUCT ||--|{ TABLE : created
    TENANT ||--o{ TRACE_ENTRY : "monitoring (volatile)"
    TENANT ||--o{ METRIC_SAMPLE : "monitoring (volatile)"
```

### L2 – Logical Scenario: Components

| Layer | Components |
|---|---|
| Domain | entities (`ColumnTable`, `Principal`, `DatabaseInstance`, `WorkloadClass`, `CalculationView`, `ServiceBinding`, `DataProduct`), types (`QueryResult`, `TraceEntry`, `MetricSample`, `Recommendation`, `IssueSummary`), services (`advisors`, `diagnosis`, `assistant`, `inspection`) |
| Ports | usecases (`ISqlUseCase`, `IBackupUseCase`, cloud use cases), repositories (`ICloudRepository`), storages (`IBlobStore`, `ICloudStateStore`, `IMonitoringStore`), gateways (`IDataProductCatalog`, `IExchangeFormat`), services (`IStatisticsSource`) |
| Application | `SqlService`, `TenantDatabases`, `AccessService`, `TenantService`, `BackupService`, `LogService`, `ExchangeService`, `HealthService`, audit decorators, cloud services |
| Persistence | `IBlobStore` adapters (`Memory`, `File`, `Sqlite`, `Postgres`, `MongoBlobStore`), stores on top of them (`BlobTenantStorage`, `BlobBackupStore`, `BlobUserStore`, …), table repositories, `CloudRepository`, records, mappers for JSON, YAML, CSV |
| Infrastructure | `DatabaseConfig`, `Workers`, `OpensslCredentialCrypto`, `HttpReplicationClient`, `DataProductCatalog`, gateway |
| Presentation | `SecurityGate`, health, REST (server and `HdbClient`), OData (tables, cloud), web console, i18n, CLI, admin client, Unix socket, webview window |
| Composition | `DatabaseContainer` (creates and connects everything), `DatabaseHost` (start, drain, stop), desktop, gateway |

### L5 – Logical States

| Object | States | Transitions |
|---|---|---|
| Instance | creating → running ⇄ stopped → deleted | create, start, stop, delete (stops first) |
| Data product (per tenant) | available → installed → available | install (rollback on error), uninstall |
| Binding | — → active → revoked | create (user created), delete (user deleted) |
| Workload class | defined → mapped → defined → deleted | delete only without mappings |
| Service | starting → running → draining → stopping | SIGTERM: not ready, delay, port closed, grace, storage closed |
| Statement (in S1) | admitted → executed → traced | rejected on concurrency/memory limit (429) |

---

## 6. Physical Resources

### P1, P2 – Resource Types and Structure

| Target | Resources | Notes |
|---|---|---|
| Computer of a user | `neko-database-desktop`, as Flatpak `io.github.UIMSolutions.NekoDatabase` | Webview window; server on a free port of 127.0.0.1, opened with a random key |
| Developer machine | programs in `build/` | `dub build --config=server|service|desktop|cli` |
| Podman, Docker | `Containerfile`; `compose.yaml` with PostgreSQL | LDC release build, Debian slim, user 10001, read-only file system possible, volume `/app/data` |
| Kubernetes | `k8s/configmap.yaml`, `secret.yaml`, `deployment.yaml` (with PVC), `service.yaml` | 1 replica, `Recreate`, probes on `/health/live` and `/health/ready` |
| SAP BTP, Cloud Foundry | `manifest.yml` (server alone) or `mta.yaml` (with `hdb-approuter`, `hdb-xsuaa`, `hdb-config`) | Container image; data in the bound PostgreSQL service |

### P3 – Resource Connectivity

| From | To | Connection |
|---|---|---|
| Browser, applications, CLI | server | HTTP (8080), HTTPS, or both (HTTPS then on 8443); each can be switched off |
| Local processes | server | Unix socket, if configured (permissions 0600) |
| Server | PostgreSQL, MongoDB | address in `HDB_POSTGRES_URL`, `HDB_MONGODB_URI`; one writer, secured by a lock in the storage |
| Target server | source server | HTTP, replication |
| Gateway | servers | HTTP; each tenant on one server |

### Configuration

Precedence: code defaults → `config/default.json` (`HDB_CONFIG`) → environment (`HDB_*`) → `VCAP_SERVICES` (`hdb-config`, bound
database). The README lists the variables. Secrets (first passwords, database addresses, XSUAA credentials) come from the
environment or service bindings, never from files in the repository.

### Stored Information

| Information | Key (storage `file`: below `data/`) | Format | Lifetime |
|---|---|---|---|
| Tables | `tenants/<t>/` | statement log, one entry per table | durable |
| Backups | `tenants/<t>/backups/*.hdbbak` | header, snapshot, SHA-256 | retention (count, ≤ 215 days) |
| Users, roles, tenants | `hdb-users.json`, `hdb-roles.json`, `hdb-tenants.json` | JSON | durable |
| Cloud state | `hdb-cloud.json` | JSON (`formatVersion`) | durable |
| Logs | `logs/*.jsonl` | JSON lines | retention per log |
| Traces, samples, accesses | server memory | ring buffers | until restart; samples 24 h |
| Data products | built-in, `dataproducts/*.json` | JSON | external |

With the storage `memory` nothing outlives the process.

---

## 7. Roadmap Aspects

### Lr – Lines of Development

All programs come from one source tree and one version. Each `dub` configuration selects an entry point and leaves out what it
does not need: `service` has no console, `cli` no console, `hdb-admin` no server code.

### Pr – Configuration Management

| Item | Fixed by |
|---|---|
| D packages | `dub.selections.json` |
| Tabler, Tabler Icons, htmx | files in `public/vendor/`, fetched with `scripts/fetch-vendor.sh` |
| Packages of the Flatpak build | `packaging/flatpak/dub-sources.json` with checksums |
| Format of backups and cloud state | version numbers in the files; older data is read |

---

## 8. Architecture Foundation

### A1 – Meta-data Definitions

| Term | Meaning |
|---|---|
| Tenant | Isolated unit with its own tables, users, backups, settings and logs |
| `default`, `system` | First tenant; scope of the system administrators, who manage tenants and never read their data |
| Instance | Tenant with a size and a performance class |
| Port, adapter | Interface the core defines; implementation that connects it with a technology |
| Blob store | Storage of named byte sequences; the only interface to files and databases |

### A8 – Standards

HTTP/1.1, TLS, JSON, YAML 1.1, CSV (RFC 4180), OData 4.0, EDM types, WKT and GeoJSON (subset), Mermaid for diagrams.

---

## 9. Business Rules

1. System administrators manage instances and tenants but never read tenant data (no table access, traces without statements).
2. Memory is 16–6144 GB in steps of 16 GB; storage ≥ 2 × memory and ≤ 32768 GB; at most 4 elastic compute nodes.
3. Backup retention is 0–215 days and applies only to scheduled and safety backups; the newest scheduled backup stays.
4. A workload class with mappings cannot be deleted; a user mapping beats a role mapping; ties go to the higher priority.
5. Concurrency and memory limits reject the statement (429); a timeout is recorded as a violation.
6. A calculation view is stored only if a trial query succeeds; filters may not contain `;` or comments.
7. Binding passwords are generated, returned once and never stored in clear text.
8. Data product installation is all-or-nothing per product; table names are `<id with _>__<table>`.
9. Trace statements never contain literal values.
10. Advisors and the assistant never bypass permission checks; every cloud action is audited.
11. The tenant of a request comes only from its login, never from a parameter of the request.
12. Only one server writes to a storage; a second one does not start.
13. An import changes all or nothing.
14. A change that the storage does not take is taken back in memory, so nothing is visible that a restart would lose.

---

## 10. Architecture Decisions

| ID | Decision | Rationale |
|---|---|---|
| AD1 | Hexagonal layout `domain / ports / application / persistence / infrastructure / presentation` | Adapters change without touching business rules; matches the platform skill layout |
| AD2 | Instance = tenant + sizing metadata | Reuses isolation, users, backups and deletion of tenants; no second lifecycle for data |
| AD3 | `MonitoredDatabases` as outermost `ISqlUseCase` decorator | Every adapter is measured and governed without code changes in adapters |
| AD4 | Monitoring data in memory | Low overhead; durable history is out of scope for an embedded engine |
| AD5 | Rule-based assistant and diagnosis | Deterministic, explainable, offline; no data leaves the server |
| AD6 | Advisors recommend, never execute | Recommendations for unsupported features (indexes, partitions, NSE) stay honest |
| AD7 | Separate OData service `/odata/v4/cloud` with login-dependent metadata | Clients bind cloud objects and calculation views without colliding with table entity sets |
| AD8 | Typed configuration with VCAP precedence | Same binary locally, in containers and on BTP |
| AD9 | GUI and CLI cloud commands use REST only | Same permissions and audit as every client; no server code in clients |
| AD10 | The approuter with XSUAA is optional; the database keeps its own authentication | Database identities and table grants stay authoritative |
| AD11 | One port for named bytes (`IBlobStore`) below all repositories | A storage technology needs one class, not one per repository; the format of the data is the same everywhere |
| AD12 | The storage makes data durable, queries run in memory | Same speed and SQL with every storage; the price is one writer per storage |
| AD13 | Server-rendered console with Tabler and htmx, compiled into the program | No build step for JavaScript, no CDN, one file to deploy |
| AD14 | The desktop program runs the same host and console as the server | One user interface; a random key replaces the login |
| AD15 | REST client generated from the server interfaces | Client and server cannot drift apart |
| AD16 | English texts are the keys of the translations | A missing translation shows English, never a technical key |

---

## 11. Quality

| Quality | Measure | Checked by |
|---|---|---|
| Separation of layers | allowed imports per layer | `tests/architecture.d` |
| Isolation of tenants | own storage scope, tenant from the login | `tests/server.d`, `tests/cli.sh` |
| Durability | committed changes are in the storage before the answer | `tests/storages.d`, `tests/cli.sh` across a restart |
| Exchangeable storage | the same tests for every adapter | `tests/storages.d` with `tests/databases.sh` |
| Complete translations | every text in de, fr and ja | `tests/texts.py`, `tests/languages.d` |

---

## 12. Traceability Matrix

| Capability | Service | Components | Interfaces |
|---|---|---|---|
| C1.1 SQL | S1 | `SqlService`, `TenantDatabases`, `MonitoredDatabases` | REST `/api/v1/sql`, OData, Unix, CLI |
| C2.1–C2.3 Provisioning | S6 | `InstanceService`, `TenantService`, `CloudRepository` | `/api/v1/cloud/instances`, OData `Instances`, CLI `instances`, GUI Instances |
| C3.1–C3.2 Backup & retention | S4 | `BackupService`, `BlobBackupStore`, `Workers` | `/api/v1/backups*`, `/backups/retention`, CLI `backups retention`, GUI Retention… |
| C3.3 Replication | S5 | `TenantReplication`, `HttpReplicationClient` | `/api/v1/replication*` |
| C4.1 Multicore | S1 | background merge thread, `SqlService.parallelStats` | Monitoring (cores) |
| C4.2 Workload | S7 | `WorkloadService`, `MonitoredDatabases`, `resolveWorkload` | `/api/v1/workloads/*`, OData `WorkloadClasses`, CLI `workloads` |
| C4.3 Advisors | S9 | `domain.services.advisors`, `AdvisorService` | `/api/v1/advisors*`, OData `Recommendations`, `RunAdvisors` |
| C5.1–C5.2 Monitoring & tracing | S8 | `MonitoredDatabases`, `MemoryMonitoringStore`, `MonitoringService` | `/api/v1/monitoring*`, OData `Traces`, `Metrics`, `TableAccess` |
| C5.3 Issue summaries | S8 | `domain.services.diagnosis` | `/api/v1/monitoring/issues`, OData `IssueSummary()` |
| C6.1 OData | S2, S14 | `ODataController`, `CloudODataController` | `/odata/v4`, `/odata/v4/cloud` |
| C6.2 Calculation views | S10 | `domain.entities.calcview`, `CalcViewService` | `/api/v1/views*`, OData `CV_<name>` |
| C6.3 Bindings | S11 | `BindingService`, `AccessService` | `/api/v1/bindings`, OData `Bindings` |
| C6.4 Data products | S12 | `DataProductService`, `DataProductCatalog` | `/api/v1/dataproducts*`, OData `DataProducts`, `InstallDataProduct` |
| C7 Security | S3 | `SecurityGate`, `AccessService`, optional approuter with XSUAA | `/api/v1/auth*`, `/api/v1/users*` |
| C8 Assistance | S13 | `domain.services.assistant`, `AssistantService` | `/api/v1/assistant`, OData `Ask`, CLI `cloud ask`, console, GUI |
| C1.4 Storage | all | `IBlobStore` and its adapters | `HDB_STORAGE` |
| C1.5 Import, export | S16 | `ExchangeService`, `IExchangeFormat` | `/api/v1/export`, `/api/v1/import`, CLI `export`, `import`, console |
| C3.4 Health, drain | S17 | `HealthService`, `DatabaseHost` | `/health*`, CLI `health` |
| C9.1 Programs | all | `DatabaseHost`, `dub.sdl` | server, service, desktop, cli, library |
| C9.2 Languages | — | `presentation.i18n` | console, error messages |
