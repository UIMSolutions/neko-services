# UML diagrams

The views of the whole system are in [naf.md](naf.md).

## Components

An arrow means "uses". Only `bootstrap` knows concrete classes.

```mermaid
flowchart TB
    subgraph presentation["presentation (driving adapters)"]
        web["web: Diet pages, htmx"]
        rest["rest: AuditLogApi"]
        odata["odata: AuditLogODataController"]
        health["http: server, sessions, health"]
        webview["webview: desktop window"]
        cli["cli: AuditLogCli"]
        client["rest: AuditLogClient"]
    end
    subgraph application
        guard["services: access guard"]
        usecases["use cases: write, retrieve, manage, access, operations"]
    end
    subgraph ports
        driving["AuditLogPorts, I…UseCase"]
        driven["I…Repository, IDocumentStorage, IPasswordHasher, IRecordFormat, IAuditEventPublisher"]
    end
    domain["domain: entities, AuditPolicy, AccessPolicy"]
    persistence["persistence: repositories and storages"]
    infrastructure["infrastructure: configuration, scrypt, JWT, formats, retention worker"]

    webview --> web
    cli --> client
    client -- HTTP --> rest
    web & rest & odata & health --> driving
    guard & usecases -. implement .-> driving
    guard --> usecases
    usecases --> driven & domain
    persistence & infrastructure -. implement .-> driven
```

## Storage classes

```mermaid
classDiagram
    class IDocumentStorage {
        <<interface>>
        +kind() string
        +query(tenant, collection, filter) StoredDocument[]
        +count(tenant, collection, filter) size_t
        +get(tenant, collection, id, out document) bool
        +put(tenant, collection, documents)
        +remove(tenant, collection, ids) size_t
        +removeOlderThan(tenant, collection, before) size_t
        +replace(tenant, collections)
        +ping()
        +close()
    }
    class DocumentTenantStore~Entity, Id, Mapper~
    class RecordArchive
    MemoryDocumentStorage ..|> IDocumentStorage
    FileDocumentStorage --|> MemoryDocumentStorage : adds a journal
    MongoDocumentStorage ..|> IDocumentStorage
    PostgresDocumentStorage ..|> IDocumentStorage
    SqliteDocumentStorage ..|> IDocumentStorage
    DocumentTenantStore --> IDocumentStorage
    RecordArchive --> IDocumentStorage : backup, import
    AuditLogRepository --> DocumentTenantStore
```

## Domain classes

```mermaid
classDiagram
    class AuditTenant
    class AuditUser
    class AuditRole
    class AuditSession
    class AuditLogEntry
    class SecurityEvent
    class DataAccessLog
    class ConfigChangeLog
    class RetentionPolicy
    class AuditConfig
    class ExportJob
    AuditTenant "1" --> "*" AuditUser
    AuditUser "*" --> "*" AuditRole
    AuditUser "1" --> "*" AuditSession
    AuditTenant "1" --> "*" AuditLogEntry
    AuditTenant "1" --> "0..1" AuditConfig
    AuditTenant "1" --> "*" RetentionPolicy
    AuditTenant "1" --> "*" ExportJob
    SecurityEvent "0..1" --> "1" AuditLogEntry
    DataAccessLog "0..1" --> "1" AuditLogEntry
    ConfigChangeLog "0..1" --> "1" AuditLogEntry
    RetentionPolicy ..> AuditLogEntry : limits age
    AuditConfig ..> AuditLogEntry : filters, masks
```

## A request

```mermaid
sequenceDiagram
    participant C as Browser or client
    participant H as HTTP server
    participant A as IAuthenticateUseCase
    participant G as Guarded port
    participant U as Use case
    participant S as IDocumentStorage
    C->>H: POST /api/v1/auditlog, session token or JWT
    H->>A: who is this?
    A-->>H: Caller (tenant, user, permissions)
    H->>G: write(request with the caller's tenant)
    alt permission missing or other tenant
        G-->>H: exception
        H-->>C: 403
    else
        G->>U: write(request)
        U->>U: AuditPolicy: wanted? mask fields
        U->>S: put(tenant, "audit_logs", document)
        H-->>C: 200 id
    end
```

## Shutdown

```mermaid
stateDiagram-v2
    [*] --> Ready
    Ready --> Draining : SIGTERM or SIGINT, /health/ready answers 503
    Draining --> Finishing : after AL_SHUTDOWN_DELAY, port closed
    Finishing --> [*] : requests done, at most 20 s
```
