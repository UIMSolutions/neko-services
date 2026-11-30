# UML — NEKO Cloud Logging Service

Diagrams of the 2.0 architecture (Mermaid). Module paths are relative to
`backend/source/neko/logging/` unless stated otherwise. See [README.md](README.md) for the
feature overview and [nafv4.md](nafv4.md) for the architecture description.

## 1. Component diagram — layers and adapters

```mermaid
flowchart LR
  subgraph Clients
    UI["Fiori 3 app<br/>frontend/ (neko.services.logging)"]
    Shipper["Log shippers<br/>(ingestor users)"]
    AR["SAP Approuter<br/>approuter/"]
  end

  subgraph Presentation["presentation/ (driving adapters)"]
    REST["http/controllers<br/>Auth · Users · Logs · Traces · Alerts<br/>ResourceController&lt;T&gt; · System"]
    OData["odata/service.d<br/>LoggingODataService"]
    Web["web/<br/>FrontendController"]
    Sec["http/security.d<br/>RequestAuthenticator · SecurityHeaders · RateLimiter"]
  end

  subgraph Ports["ports/"]
    UCP["usecases/<br/>IAuthenticationUseCase · IUserManagementUseCase<br/>ILogIngestionUseCase · ILogSearchUseCase · ITraceUseCase<br/>IAlertUseCase · IResourceUseCase&lt;T&gt; · IOverviewUseCase · IRetentionUseCase"]
    RP["repositories/<br/>ITenantRepository&lt;T&gt; · ILogEntryRepository<br/>ISpanRepository · IUserRepository · IRefreshTokenRepository"]
    GW["gateways/<br/>ITokenService · IPasswordHasher<br/>ISecretGenerator · INotifier"]
    ST["storages/<br/>ISnapshotStorage · ISnapshotable"]
  end

  subgraph Application["application/"]
    UC["usecases/<br/>AuthenticationService · UserManagementService<br/>LogIngestionService · LogSearchService · TraceService<br/>AlertService · ResourceService&lt;T&gt; · OverviewService · RetentionService"]
    BS["services/BootstrapService"]
    DTO["dtos/<br/>Principal · TokenResponse · UserDto · IngestLogRequest …"]
  end

  subgraph Domain["domain/ (framework free)"]
    ENT["entities/<br/>LogEntry · Span · LogStream · Dashboard · RetentionPolicy<br/>AlertRule · Alert · NotificationChannel · Pipeline · User · RefreshToken"]
    DS["services/<br/>validators · AlertEvaluator · PipelineProcessorService<br/>RetentionEvaluator · AccessPolicy · PasswordPolicy"]
    TY["types/ · enumerations/ · exceptions/"]
  end

  subgraph Infra["infrastructure/ + persistence/ (driven adapters)"]
    SECI["security/<br/>Hs256TokenService · XsuaaTokenVerifier (RS256)<br/>Pbkdf2PasswordHasher · SecureSecretGenerator"]
    CLI["clients/HttpNotifier"]
    WRK["workers/<br/>RetentionWorker · SnapshotWorker"]
    CFG["configuration/LoggingConfig"]
    CON["container.d<br/>(composition root)"]
    REPO["persistence/repositories/<br/>MemoryTenantRepository&lt;T&gt; · MemoryLogEntryRepository<br/>MemorySpanRepository · MemoryUserRepository · MemoryRefreshTokenRepository"]
    STO["persistence/storages/<br/>JsonFileSnapshotStorage · MemorySnapshotStorage"]
  end

  UI -->|"REST + OData, Bearer JWT"| AR
  UI -.->|"local dev (direct)"| REST
  AR -->|"forwards XSUAA JWT"| REST
  AR --> OData
  Shipper -->|"POST /api/v1/logs"| REST
  REST --> Sec
  OData --> Sec
  Sec --> UCP
  REST --> UCP
  OData --> UCP
  UC -. implements .-> UCP
  UC --> DS
  UC --> ENT
  UC --> RP
  UC --> GW
  REPO -. implements .-> RP
  REPO -. implements .-> ST
  STO -. implements .-> ST
  SECI -. implements .-> GW
  CLI -. implements .-> GW
  WRK --> UCP
  WRK --> ST
  CON --> UC
  CON --> REPO
  CON --> SECI
  CFG --> CON
```

## 2. Class diagram — domain entities

```mermaid
classDiagram
    direction LR
    class TenantScoped~IdT~ {
        <<mixin>>
        +IdT id
        +TenantId tenantId
        +long createdAt
        +long updatedAt
        +UserId createdBy
    }
    class LogEntry {
        +LogStreamId streamId
        +long timestamp
        +LogLevel level
        +string source
        +string message
        +string[string] attributes
        +TraceId traceId
        +SpanId spanId
        +string correlationId
        +string componentName
        +string[] tags
    }
    class Span {
        +TraceId traceId
        +SpanId parentSpanId
        +string operationName
        +string serviceName
        +long startTime
        +long endTime
        +long durationMs
        +SpanStatus status
        +SpanKind kind
        +SpanEvent[] events
    }
    class LogStream {
        +string name
        +LogSourceType sourceType
        +RetentionPolicyId retentionPolicyId
        +bool isActive
    }
    class RetentionPolicy {
        +string name
        +DataType dataType
        +int retentionDays
        +bool isDefault
        +bool isActive
    }
    class AlertRule {
        +string name
        +AlertCondition condition
        +string field
        +string pattern
        +LogLevel minLevel
        +LogStreamId streamId
        +double thresholdValue
        +ThresholdOperator thresholdOperator
        +int evaluationWindowSeconds
        +bool suppressWhileOpen
        +AlertSeverity severity
        +NotificationChannelId[] channelIds
        +bool isEnabled
    }
    class Alert {
        +AlertRuleId ruleId
        +AlertSeverity severity
        +AlertState state
        +string message
        +long matchCount
        +LogEntryId sampleLogEntryId
        +long triggeredAt
        +acknowledge(UserId, long)
        +resolve(UserId, long)
        +isActive() bool
    }
    class NotificationChannel {
        +string name
        +ChannelType channelType
        +ChannelState state
        +string[] emailRecipients
        +string url
        +string secret «write-only»
        +string lastError
    }
    class Pipeline {
        +string name
        +PipelineSourceType sourceType
        +PipelineFormat format
        +PipelineProcessor[] processors
        +LogStreamId targetStreamId
        +bool isActive
        +long processedCount
        +long droppedCount
    }
    class Dashboard {
        +string name
        +bool isDefault
        +DashboardPanel[] panels
    }
    class User {
        +string userName
        +string displayName
        +string email
        +string passwordHash «PBKDF2, never exposed»
        +UserRole[] roles
        +bool isActive
        +int failedLogins
        +long lockedUntil
        +isLocked(long) bool
        +hasRole(UserRole) bool
    }
    class RefreshToken {
        +UserId userId
        +string tokenHash «SHA-256»
        +long expiresAt
        +bool revoked
        +RefreshTokenId replacedBy
        +isUsable(long) bool
    }

    TenantScoped <|.. LogEntry
    TenantScoped <|.. Span
    TenantScoped <|.. LogStream
    TenantScoped <|.. RetentionPolicy
    TenantScoped <|.. AlertRule
    TenantScoped <|.. Alert
    TenantScoped <|.. NotificationChannel
    TenantScoped <|.. Pipeline
    TenantScoped <|.. Dashboard
    TenantScoped <|.. User
    TenantScoped <|.. RefreshToken

    LogEntry --> LogStream : streamId
    LogEntry ..> Span : traceId / spanId
    LogStream --> RetentionPolicy : retentionPolicyId
    Pipeline --> LogStream : targetStreamId
    AlertRule --> NotificationChannel : channelIds *
    AlertRule --> LogStream : streamId (optional)
    Alert --> AlertRule : ruleId
    Alert --> LogEntry : sampleLogEntryId
    RefreshToken --> User : userId
```

## 3. Class diagram — security and use cases

```mermaid
classDiagram
    direction TB
    class IAuthenticationUseCase {
        <<interface>>
        +login(LoginRequest) TokenResponse
        +refresh(RefreshRequest) TokenResponse
        +logout(Principal, string refreshToken, bool everywhere)
        +authenticate(string bearer) Principal
        +changePassword(Principal, ChangePasswordRequest)
        +currentUser(Principal) UserDto
    }
    class AuthenticationService {
        -IUserRepository users
        -IRefreshTokenRepository refreshTokens
        -ITokenService localTokens
        -ITokenService[] externalVerifiers
        -IPasswordHasher hasher
        -ISecretGenerator secrets
        -AuthSettings settings
        -issueTokens(User) TokenResponse
    }
    class ITokenService {
        <<interface>>
        +issue(TokenClaims) string
        +verify(string, long now, out TokenClaims, out string error) bool
    }
    class Hs256TokenService
    class XsuaaTokenVerifier {
        -RsaPublicKey key
        -string xsappname
        -string clientId
    }
    class IPasswordHasher {
        <<interface>>
        +hash(string) string
        +verify(string, string) bool
        +needsRehash(string) bool
    }
    class Pbkdf2PasswordHasher
    class Principal {
        +TenantId tenantId
        +UserId userId
        +string[] scopes
        +string authMethod
        +can(Scope) bool
        +require(Scope)
    }
    class AccessPolicy {
        +scopesFor(UserRole[]) Scope[]
        +scopeClaims(UserRole[]) string[]
        +grants(string[] claims, Scope) bool
    }
    class RequestAuthenticator {
        +require(HTTPServerRequest) Principal
        +optional(HTTPServerRequest) Principal
    }
    class ResourceService~T~ {
        -ITenantRepository~T~ repository
        -Scope writeScope
        -ReferenceCheck~T~ checkReferences
        +list() / get() / create() / update() / remove()
    }

    IAuthenticationUseCase <|.. AuthenticationService
    ITokenService <|.. Hs256TokenService
    ITokenService <|.. XsuaaTokenVerifier
    IPasswordHasher <|.. Pbkdf2PasswordHasher
    AuthenticationService --> ITokenService
    AuthenticationService --> IPasswordHasher
    AuthenticationService ..> Principal : creates
    Principal ..> AccessPolicy : grants()
    RequestAuthenticator --> IAuthenticationUseCase
    ResourceService ..> Principal : require(scope)
```

## 4. Sequence — login, authenticated request, refresh

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant UI as Fiori app (session.js)
    participant AC as AuthController
    participant AS as AuthenticationService
    participant UR as IUserRepository
    participant RT as IRefreshTokenRepository
    participant JWT as Hs256TokenService

    U->>UI: user name + password
    UI->>AC: POST /api/v1/auth/login
    AC->>AC: RateLimiter.allow(client IP)
    AC->>AS: login(LoginRequest)
    AS->>UR: tryFindByUserName(tenant, name)
    AS->>AS: PBKDF2 verify, lockout check
    AS->>JWT: issue(claims: sub, zid, scope, exp)
    AS->>RT: save(RefreshToken{sha256(value)})
    AS-->>AC: TokenResponse
    AC-->>UI: access_token, refresh_token, user
    UI->>UI: sessionStorage + OData header + refresh timer

    UI->>AC: GET /odata/v4/logging/LogEntries (Bearer)
    Note over AC,AS: RequestAuthenticator → authenticate(token):<br/>verify signature / exp / iss / aud, user still active

    UI->>AC: POST /api/v1/auth/refresh {refreshToken} (≈1 min before exp or on 401)
    AC->>AS: refresh()
    AS->>RT: tryFindByHash(sha256(token))
    alt token already rotated (reuse)
        AS->>RT: revokeAllForUser()
        AS-->>UI: 401 → login page
    else valid
        AS->>JWT: issue(new access token)
        AS->>RT: old.revoked = true, replacedBy = new
        AS-->>UI: new token pair
    end
```

## 5. Sequence — ingestion with pipeline and alerting

```mermaid
sequenceDiagram
    autonumber
    participant S as Log shipper (ingestor)
    participant LC as LogController
    participant LI as LogIngestionService
    participant PP as PipelineProcessorService
    participant LR as MemoryLogEntryRepository
    participant AL as AlertService
    participant EV as AlertEvaluator
    participant N as HttpNotifier

    S->>LC: POST /api/v1/logs {level, message, pipelineId?}
    LC->>LI: ingest(principal, request)
    LI->>LI: principal.require(Ingest)
    opt pipelineId given
        LI->>PP: apply(entry, pipeline)  (filter · minLevel · redact · enrich)
        PP-->>LI: keep / drop
    end
    LI->>LI: ensureValid(entry)
    LI->>LR: append(entry)  (ring buffer, id index)
    LI->>AL: evaluate(entry)
    loop enabled rules of the tenant
        AL->>EV: matches(entry, rule)
        opt threshold rule
            AL->>LR: countSince(window, matches)
        end
        alt open alert for rule and suppressWhileOpen
            AL->>AL: matchCount++
        else
            AL->>AL: save new Alert (open)
            AL->>N: deliver(channel, alert)  (async task, HMAC-signed webhook)
        end
    end
    LC-->>S: 201 LogEntry (202 {dropped:true} if filtered)
```

## 6. State machine — alert

```mermaid
stateDiagram-v2
    [*] --> open : rule matched
    open --> open : further matches (suppressWhileOpen)
    open --> acknowledged : POST /alerts/{id}/acknowledge
    open --> resolved : POST /alerts/{id}/resolve
    acknowledged --> resolved : POST /alerts/{id}/resolve
    resolved --> [*] : retention purge
```

## 7. Deployment diagram

```mermaid
flowchart TB
  subgraph BTP["SAP BTP — Cloud Foundry space"]
    APR["logging-approuter<br/>(approuter.nodejs, serves resources/)"]
    SRV["logging-srv<br/>(binary_buildpack, neko-logging-service)"]
    XS[("logging-xsuaa<br/>xsuaa / application")]
    UPS[("logging-config<br/>user-provided: jwtSecret, adminPassword")]
  end
  Browser((Browser)) -->|HTTPS| APR
  APR -->|"destination logging-srv<br/>forwardAuthToken"| SRV
  APR -.binds.- XS
  SRV -.binds: verificationkey.- XS
  SRV -.binds.- UPS
  Shippers((Log shippers)) -->|"HTTPS + Bearer"| SRV

  subgraph K8s["Kubernetes alternative (k8s/)"]
    POD["Deployment cloud-logging<br/>1 replica, Recreate"]
    PVC[("PVC cloud-logging-data<br/>/app/data snapshots")]
    SEC[("Secret cloud-logging-secrets")]
    POD --- PVC
    POD --- SEC
  end
```
