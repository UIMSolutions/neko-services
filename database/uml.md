# UML — neko.services.database (NEKO Database, hdb)

Diagrams in Mermaid. Names are D module and type names below `source/neko/services/database`; fields are abbreviated to
what matters for the design.

## Component Diagram — Hexagonal Architecture

```mermaid
flowchart LR
    subgraph Clients
        BR[Browser]
        WV[Desktop window]
        CLI[neko-database-cli]
        GUI[hdb-admin]
        APP[Applications]
    end

    subgraph Presentation["presentation (driving adapters)"]
        GATE[http<br/>SecurityGate, health,<br/>language, responses]
        WEB[web<br/>SqlAdminUi, CloudUi, PageFrame]
        REST[rest<br/>I...RestApi, services]
        OD[odata<br/>tables and cloud]
        UNIX[unix]
        I18N[i18n<br/>en, de, fr, ja]
    end

    subgraph Application
        MON[MonitoredDatabases]
        AUD[AuditedDatabases]
        TDB[TenantDatabases]
        SQL[SqlService<br/>column engine]
        EX[ExchangeService]
        HS[HealthService]
        ACC[AccessService, TenantService,<br/>LogService]
        CLOUD[cloud services]
    end

    DOM[domain<br/>entities, types, rules]

    subgraph Ports
        PIN[usecases<br/>ISqlUseCase, IBackupUseCase,<br/>IExchangeUseCase, IHealthUseCase, ...]
        POUT[repositories, storages, gateways<br/>IBlobStore, ITableRepository,<br/>IBackupStore, IExchangeFormat, ...]
    end

    subgraph Persistence
        REPO[repositories and stores<br/>tables, Blob...Store, CloudRepository]
        MAP[mappers, records<br/>Json/Yaml/CsvExchangeFormat]
        BLOB[storages/blobs<br/>Memory, File, Sqlite, Postgres, Mongo]
    end

    INFRA[infrastructure<br/>DatabaseConfig, Workers, crypto,<br/>logging, clients, gateway]
    ROOT[composition<br/>DatabaseContainer, DatabaseHost]

    BR --> GATE
    WV --> GATE
    APP --> GATE
    GUI --> GATE
    CLI -->|HdbClient| GATE
    CLI --> UNIX
    GATE --> WEB & REST & OD
    WEB --> I18N
    WEB & REST & OD & UNIX --> PIN
    PIN --> MON --> AUD --> TDB --> SQL
    PIN --> EX & HS & ACC & CLOUD
    EX --> PIN
    Application --> DOM
    SQL & TDB & ACC & CLOUD & HS & EX --> POUT
    POUT -.implemented by.-> REPO & MAP
    REPO --> BLOB
    INFRA -.implements.-> POUT
    ROOT -.creates and connects.-> Presentation & Application & Persistence & INFRA
```

## Package Diagram — Programs and Layers

```mermaid
flowchart TB
    server[server] --> host[DatabaseHost]
    service[service<br/>version HdbHeadless] --> host
    desktop[desktop<br/>version HdbDesktop] --> window[webview window] --> host
    library[library] --> host
    library --> embedded[HdbDatabase]
    library --> client[HdbClient]
    cli[cli] --> client
    cli --> embedded
    host --> container[DatabaseContainer]
    host --> gw[gateway mode]
    container --> layers[presentation, application, persistence, infrastructure]
    client --> contract[rest.interfaces]
    layers --> contract
```

The console (`presentation/web`) is not compiled into `service` and `cli`.

## Class Diagram — Storage

```mermaid
classDiagram
    class IBlobStore {
        <<interface>>
        +kind() string
        +read(key, limit) ubyte[]
        +write(key, content)
        +append(key, content)
        +remove(key)
        +list(directory) BlobInfo[]
        +removeTree(directory)
        +claim()
        +ping()
        +close()
    }
    class MemoryBlobStore
    class FileBlobStore {
        flock on the data directory
    }
    class SqliteBlobStore
    class PostgresBlobStore {
        libpq, loaded at run time
    }
    class MongoBlobStore {
        lease in hdb_lock
    }
    class ScopedBlobStore {
        one prefix per tenant
    }
    MemoryBlobStore ..|> IBlobStore
    FileBlobStore ..|> IBlobStore
    SqliteBlobStore ..|> IBlobStore
    PostgresBlobStore ..|> IBlobStore
    MongoBlobStore ..|> IBlobStore
    ScopedBlobStore ..|> IBlobStore
    ScopedBlobStore --> IBlobStore : inner
    BlobTenantStorage --> IBlobStore
    BlobStatementLog --> IBlobStore
    BlobBackupStore --> IBlobStore
    BlobUserStore --> IBlobStore
    BlobRoleStore --> IBlobStore
    BlobTenantStore --> IBlobStore
    BlobLogStore --> IBlobStore
    BlobCloudStateStore --> IBlobStore
    BlobReplicationConfigStore --> IBlobStore
    HealthService --> IBlobStore : ping
```

## Class Diagram — Import, Export and REST Client

```mermaid
classDiagram
    class IExchangeUseCase {
        <<interface>>
        +formats() string[]
        +exportTables(format, tables) ExportResult
        +importTables(ImportRequest) ImportReport
    }
    class IExchangeFormat {
        <<interface>>
        +name() string
        +manyTables() bool
        +encode(tables) string
        +decode(content) ExchangeTable[]
    }
    class IDataRestApi {
        <<interface>>
    }
    class HdbClient {
        +system, sql, tables, auth, users
        +tenants, networks, backups, data, logs
        +login(tenant, user, password)
        +logout()
        +health(probe) RestHealth
        +run(work)$
    }
    ExchangeService ..|> IExchangeUseCase
    ExchangeService --> ISqlUseCase : as the caller
    ExchangeService --> IExchangeFormat
    JsonExchangeFormat ..|> IExchangeFormat
    YamlExchangeFormat ..|> IExchangeFormat
    CsvExchangeFormat ..|> IExchangeFormat
    DataRestApi ..|> IDataRestApi : server side
    DataRestApi --> IExchangeUseCase
    HdbClient --> IDataRestApi : RestInterfaceClient
    HdbSqlClient ..|> ISqlUseCase
    HdbSqlClient --> HdbClient
```

## State Diagram — Life of the Service

```mermaid
stateDiagram-v2
    [*] --> starting
    starting --> [*] : invalid setting, storage in use or unreachable
    starting --> running : storage claimed, tables loaded, port open
    running --> draining : SIGTERM or SIGINT
    note right of running : live 200, ready 200 (503 while the storage does not answer)
    draining --> stopping : HDB_SHUTDOWN_DELAY_SECONDS
    note right of draining : live 200, ready 503, requests still work
    stopping --> [*] : running requests done or HDB_SHUTDOWN_GRACE_SECONDS, storage closed
```

## Sequence Diagram — Request with Tenant Isolation

```mermaid
sequenceDiagram
    participant C as Client
    participant G as SecurityGate
    participant A as AccessService
    participant U as Console or REST
    participant T as TenantDatabases
    participant S as SqlService of the tenant
    participant B as ScopedBlobStore
    C->>G: request with token or cookie
    G->>G: changing request from another site: 403
    G->>A: authenticate(token, address)
    A-->>G: Principal (tenant, role, grants)
    G->>U: principal of this task
    U->>T: execute(sql), without a tenant parameter
    T->>T: tenant comes from the principal
    T->>S: execute
    S->>B: append to tenants/(tenant)/hdb.log
    B-->>S: durable
    S-->>C: result
```

## Sequence Diagram — Import

```mermaid
sequenceDiagram
    participant C as CLI, console or REST
    participant E as ExchangeService
    participant F as IExchangeFormat
    participant Q as ISqlUseCase (secured, audited)
    C->>E: importTables(format, content, mode, dryRun)
    E->>F: decode(content)
    F-->>E: tables
    E->>Q: BEGIN
    loop each table
        E->>Q: CREATE TABLE if missing, DELETE if replace
        E->>Q: INSERT, 500 rows per statement
    end
    alt error or dryRun
        E->>Q: ROLLBACK
    else
        E->>Q: COMMIT
    end
    E-->>C: ImportReport
```

## Class Diagram — Cloud Domain Entities

```mermaid
classDiagram
    class DatabaseInstance {
        +string name
        +string description
        +PerformanceClass performanceClass
        +size_t memoryGb
        +size_t storageGb
        +bool nseEnabled
        +size_t ecnNodes
        +string region
        +string version_
        +vcpus() size_t
    }
    class WorkloadClass {
        +string name
        +int priority
        +size_t statementTimeoutSeconds
        +size_t statementMemoryLimitMb
        +size_t totalStatementLimit
        +size_t statementThreadLimit
        +bool enabled
    }
    class WorkloadMapping {
        +string name
        +string workloadClass
        +string userName
        +string roleName
    }
    class CalculationView {
        +string name
        +CalcViewType viewType
        +string baseTable
        +CalcJoin[] joins
        +CalcAttribute[] attributes
        +CalcMeasure[] measures
        +string filter
    }
    class CalcJoin {
        +string table
        +bool left
        +string leftColumn
        +string rightColumn
    }
    class CalcAttribute {
        +string column
        +string label
    }
    class CalcMeasure {
        +string column
        +Aggregation aggregation
        +string label
    }
    class ServiceBinding {
        +string name
        +string application
        +string user
        +string role
    }
    class BindingCredentials {
        +string host
        +ushort port
        +string odataUrl
        +string user
        +string password
    }
    class DataProduct {
        +string id
        +string version_
        +DataProductTable[] tables
    }
    class DataProductTable {
        +string name
        +DataProductColumn[] columns
        +string[][] rows
    }
    class InstalledProduct {
        +string productId
        +string prefix
        +string[] tables
    }
    class TraceEntry {
        +ulong id
        +string kind
        +string statement
        +double durationMs
        +string error
    }
    class MetricSample {
        +string time
        +size_t statements
        +double avgMs
        +ulong memoryBytes
        +double cpuPercent
    }
    class Recommendation {
        +AdvisorKind advisor
        +Severity severity
        +string target
        +string action
    }
    class IssueSummary {
        +IssueGroup[] groups
        +string rootCause
        +string resolution
        +string text
    }

    CalculationView *-- CalcJoin
    CalculationView *-- CalcAttribute
    CalculationView *-- CalcMeasure
    WorkloadMapping --> WorkloadClass : workloadClass
    DataProduct *-- DataProductTable
    InstalledProduct ..> DataProduct : productId
    ServiceBinding ..> BindingCredentials : issued once
    IssueSummary ..> TraceEntry : summarizes

    class PerformanceClass {
        <<enumeration>>
        compute
        memory
        highMemory
    }
    class AdvisorKind {
        <<enumeration>>
        index
        nse
        partition
        performanceClass
        ecn
    }
    class Aggregation {
        <<enumeration>>
        sum
        count
        avg
        min
        max
        countDistinct
    }
    class InstanceStatus {
        <<enumeration>>
        creating
        running
        stopped
        error
    }
```

## Class Diagram — Domain Services

```mermaid
classDiagram
    class advisors {
        <<module>>
        +runAdvisors(AdvisorInput, AdvisorKind[], AdvisorSettings) Recommendation[]
        +indexAdvisor()
        +nseAdvisor()
        +partitionAdvisor()
        +performanceClassAdvisor()
        +ecnAdvisor()
        +estimatedBytes(TableStats) ulong
    }
    class diagnosis {
        <<module>>
        +summarize(TraceEntry[], string now) IssueSummary
        +normalizeMessage(string) string
    }
    class assistant {
        <<module>>
        +parseMessage(string) AssistantIntent[]
        +splitBatch(string) string[]
        +guideSteps(string topic) string[]
    }
    class inspection {
        <<module>>
        +inspect(string sql) StatementShape
        +normalizeStatement(string) string
    }
    class calcview {
        <<module>>
        +validate(CalculationView)
        +toSql(CalculationView, CalcQuery) string
        +outputColumns(CalculationView) string[]
    }
    class AdvisorInput {
        +TableStats[] stats
        +TableAccess[] access
        +MetricSample[] samples
        +TraceEntry[] traces
        +DatabaseInstance instance
    }
    advisors ..> AdvisorInput
    diagnosis ..> inspection
```

## Class Diagram — Use Cases, Ports and Services

```mermaid
classDiagram
    class ISqlUseCase {
        <<interface>>
        +execute()
        +executeIn()
        +listTables()
        +stats()
        +mergeDelta()
        +checkpoint()
    }
    class IBackupUseCase {
        <<interface>>
        +create()
        +restore()
        +schedule()
        +updateSchedule()
        +updateRetention(int)
    }
    class IInstanceUseCase {
        <<interface>>
        +listInstances()
        +createInstance()
        +updateInstance()
        +startInstance()
        +stopInstance()
        +deleteInstance()
        +instanceMetrics()
        +instanceAdvisors()
    }
    class IWorkloadUseCase {
        <<interface>>
        +listClasses()
        +saveClass()
        +deleteClass()
        +listMappings()
        +saveMapping()
        +deleteMapping()
    }
    class IMonitoringUseCase {
        <<interface>>
        +overview()
        +traces()
        +configureTrace()
        +clearTraces()
        +tableAccess()
        +issueSummary()
    }
    class IAdvisorUseCase {
        <<interface>>
        +runAdvisors()
        +recommendations()
    }
    class ICalcViewUseCase {
        <<interface>>
        +listViews()
        +saveView()
        +deleteView()
        +queryView()
        +viewSql()
    }
    class IBindingUseCase {
        <<interface>>
        +listBindings()
        +createBinding()
        +deleteBinding()
    }
    class IDataProductUseCase {
        <<interface>>
        +catalog()
        +install()
        +uninstall()
    }
    class IAssistantUseCase {
        <<interface>>
        +ask(Principal, string) AssistantReply
    }
    class ICloudRepository {
        <<interface>>
        +instances()
        +saveInstance()
        +tenantState()
        +saveTenantState()
    }
    class IMonitoringStore {
        <<interface>>
        +appendTrace()
        +traces()
        +appendSample()
        +countAccess()
        +access()
    }
    class IDataProductCatalog {
        <<interface>>
        +products()
        +product(id)
    }
    class IStatisticsSource {
        <<interface>>
        +openTenants()
        +statsOf(tenant)
    }

    class MonitoredDatabases
    class InstanceService
    class WorkloadService
    class MonitoringService
    class AdvisorService
    class CalcViewService
    class BindingService
    class DataProductService
    class AssistantService
    class CloudServices {
        +MonitoredDatabases sql
        +InstanceService instances
        +AssistantService assistant
    }
    class TenantDatabases
    class CloudRepository
    class MemoryMonitoringStore
    class DataProductCatalog

    MonitoredDatabases ..|> ISqlUseCase
    MonitoredDatabases --> ISqlUseCase : inner (audited)
    MonitoredDatabases --> ICloudRepository
    MonitoredDatabases --> IMonitoringStore
    TenantDatabases ..|> ISqlUseCase
    TenantDatabases ..|> IBackupUseCase
    TenantDatabases ..|> IStatisticsSource
    InstanceService ..|> IInstanceUseCase
    InstanceService --> ITenantUseCase
    WorkloadService ..|> IWorkloadUseCase
    MonitoringService ..|> IMonitoringUseCase
    AdvisorService ..|> IAdvisorUseCase
    CalcViewService ..|> ICalcViewUseCase
    BindingService ..|> IBindingUseCase
    BindingService --> IAccessUseCase
    DataProductService ..|> IDataProductUseCase
    DataProductService --> IDataProductCatalog
    AssistantService ..|> IAssistantUseCase
    AssistantService --> IInstanceUseCase
    AssistantService --> IMonitoringUseCase
    AssistantService --> IAdvisorUseCase
    CloudServices *-- MonitoredDatabases
    CloudServices *-- InstanceService
    CloudServices *-- AssistantService
    CloudRepository ..|> ICloudRepository
    MemoryMonitoringStore ..|> IMonitoringStore
    DataProductCatalog ..|> IDataProductCatalog
```

## State Diagram — Instance Lifecycle

```mermaid
stateDiagram-v2
    [*] --> creating : createInstance (sizing validated)
    creating --> running : tenant + first admin created
    creating --> [*] : validation or conflict error
    running --> stopped : stopInstance (sessions end)
    stopped --> running : startInstance
    running --> running : updateInstance (resize, class, NSE, ECN)
    stopped --> [*] : deleteInstance (data, users, backups purged)
    running --> [*] : deleteInstance (stops first)
```

## Activity Diagram — Statement through `MonitoredDatabases`

```mermaid
flowchart TD
    A[executeIn tx, sql] --> B{principal is tenant user?}
    B -- no --> Z[inner.executeIn: core rejects or system path]
    B -- yes --> C[resolveWorkload user, role]
    C --> D{concurrency limit reached?}
    D -- yes --> V1[trace violation] --> E1[throw WorkloadLimitExceeded 429]
    D -- no --> F[inFlight++ / measure]
    F --> G[inner.executeIn: audit → tenant → SqlService]
    G -->|exception| H[count error, trace error if enabled] --> R1[rethrow]
    G -->|result| I[count statement + table accesses]
    I --> J{result > memory limit?}
    J -- yes --> V2[trace violation] --> E2[throw WorkloadLimitExceeded]
    J -- no --> K{duration > timeout?}
    K -- yes --> V3[trace violation, keep result]
    K -- no --> L
    V3 --> L{duration ≥ expensive threshold?}
    L -- yes --> T1[trace expensive]
    L -- no --> M{SQL trace on?}
    M -- yes --> T2[trace sql]
    M -- no --> RET[return result]
    T1 --> RET
    T2 --> RET
```

## Activity Diagram — Install a Data Product

```mermaid
flowchart TD
    A[install actor, id] --> B[requireTenantPermission manageDataProducts]
    B --> C[catalog.product id → validate]
    C --> D{already installed?}
    D -- yes --> X[Conflict 409]
    D -- no --> E[installStatements prefix]
    E --> F[execute CREATE TABLE / INSERT via secured SQL]
    F -->|error| G[DROP created tables] --> Y[rethrow]
    F -->|ok| H[save InstalledProduct in TenantCloudState]
```

## Sequence Diagram — Client queries a Calculation View over OData

```mermaid
sequenceDiagram
    actor U as OData client
    participant GATE as SecurityGate
    participant OD as CloudODataController
    participant CV as CalcViewService
    participant MON as MonitoredDatabases
    participant AUD as AuditedDatabases
    participant TDB as TenantDatabases / SqlService
    U->>GATE: GET /odata/v4/cloud/CV_REVENUE?$orderby=REVENUE desc (Bearer)
    GATE->>GATE: authenticate token → Principal (TaskLocal)
    GATE->>OD: dispatch
    OD->>OD: entitySets(actor) incl. CV_<name> per view
    OD->>CV: queryView(actor, "REVENUE", CalcQuery)
    CV->>CV: toSql(view, query)
    CV->>MON: execute(SELECT ... GROUP BY ...)
    MON->>AUD: executeIn (workload + trace)
    AUD->>TDB: executeIn (table permissions, audit "data")
    TDB-->>CV: QueryResult
    CV-->>OD: rows renamed to output columns
    OD-->>U: {"@odata.context": "$metadata#CV_REVENUE", "value": [...]}
```

## Sequence Diagram — Assistant batch

```mermaid
sequenceDiagram
    actor A as Admin
    participant R as REST /api/v1/assistant
    participant S as AssistantService
    participant P as domain.assistant.parseMessage
    participant M as MonitoringService
    participant B as IBackupUseCase
    A->>R: "status, then create a backup labeled nightly"
    R->>S: ask(actor, message)
    S->>P: parseMessage
    P-->>S: [instanceStatus, createBackup("nightly")]
    S->>M: overview(actor)
    M-->>S: MonitoringOverview
    S->>B: create("nightly")
    B-->>S: BackupInfo
    S-->>R: AssistantReply {text, steps[2], suggestions}
    R-->>A: 200 JSON
```

## Sequence Diagram — System administrator creates an instance with the CLI

```mermaid
sequenceDiagram
    actor O as Operator
    participant C as neko-database-cli cloud
    participant R as REST
    participant I as InstanceService
    participant T as TenantService
    participant CR as CloudRepository
    O->>C: instances create acme --memory 64 --class compute
    C->>R: POST /api/v1/auth/login (tenant system)
    C->>R: POST /api/v1/cloud/instances
    R->>I: createInstance(actor, spec)
    I->>I: validateSizing
    I->>T: createTenant(name, admin)
    T-->>I: TenantInfo
    I->>CR: saveInstance
    I-->>R: InstanceInfo (audit "instances")
    R-->>C: 201 JSON
    C->>R: POST /api/v1/auth/logout
```

## Component Diagram — Admin Client hdb-admin (MVC)

```mermaid
flowchart LR
    WV[webview window<br/>WebKitGTK / WebKit / WebView2]
    subgraph controllers
        WIN[window.d runAdminClient]
        HTTP[http.d loopback server<br/>127.0.0.1, key cookie]
        APP[app.d AdminApp<br/>routes, session]
    end
    subgraph views
        HT[html.d layout, tables, forms,<br/>dialogs, Tabler + htmx assets]
        PG[pages.d Tables, Console, Stats,<br/>Backups, Users, Tenants, Logs]
        CL[cloud.d Instances, Monitoring, Advisors,<br/>Workloads, Views, Bindings,<br/>Data products, Assistant]
    end
    subgraph models
        API[api.d HdbClient<br/>@safe REST client]
        TR[transport.d CurlTransport<br/>IHttpTransport]
    end
    WIN --> WV
    WIN --> HTTP
    WV -->|htmx requests| HTTP --> APP
    APP --> PG & CL --> HT
    APP --> API --> TR
```

## Sequence Diagram — Desktop Program

```mermaid
sequenceDiagram
    actor U as User
    participant W as Main thread (webview window)
    participant H as Second thread (DatabaseHost)
    U->>W: start
    W->>H: start with mode desktop, port 0, storage file
    H-->>W: address with /admin/enter/(random key)
    W->>H: open the address
    H-->>W: cookie for the local user, then the console
    U->>W: close
    W->>H: stop: drain, close the storage
```

## Deployment Diagram

```mermaid
flowchart TB
    Browser --> AR
    Browser --> SRV
    Browser --> SVC
    Browser --> POD
    subgraph BTP["SAP BTP, Cloud Foundry (manifest.yml or mta.yaml)"]
        AR[hdb-approuter] --> SRV["hdb-srv<br/>container image, 1 instance"]
        AR --- X[(hdb-xsuaa)]
        SRV --- PG1[(hdb-db<br/>PostgreSQL)]
        SRV --- CFG[(hdb-config)]
    end
    subgraph K8S["Kubernetes (k8s/)"]
        SVC[Service hdb] --> DEP["Deployment hdb<br/>1 replica, Recreate"]
        DEP --- PVC[(PVC hdb-data)]
    end
    subgraph LOCAL["Podman or Docker (compose.yaml)"]
        POD[hdb] --- PG2[(PostgreSQL 17)]
    end
    subgraph PC["Computer of a user"]
        FP["Flatpak<br/>neko-database-desktop"] --- HOME[(own data directory)]
    end
```
