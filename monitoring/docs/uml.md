# UML — NEKO Cloud Monitoring Service

Diagrams of the 2.0 architecture (Mermaid). Module paths are relative to
`backend/source/neko/monitoring/` unless stated otherwise. See [README.md](README.md) for the
feature overview and [nafv4.md](nafv4.md) for the architecture description.

## 1. Component diagram — layers and adapters

```mermaid
flowchart LR
  subgraph Clients
    UI["Fiori 3 app<br/>frontend/ (neko.monitoring)"]
    Agent["Monitoring agents<br/>(agent users / XSUAA clients)"]
    AR["SAP Approuter<br/>approuter/"]
  end

  subgraph Presentation["presentation/ (driving adapters)"]
    REST["http/controllers<br/>Auth · Users · Metrics · CheckExecution · Alerts<br/>ResourceController&lt;T&gt; · System"]
    OData["odata/service.d<br/>MonitoringODataService"]
    Web["web/<br/>FrontendController"]
    Sec["http/security.d<br/>RequestAuthenticator · SecurityHeaders · RateLimiter"]
  end

  subgraph Ports["ports/"]
    UCP["usecases/<br/>IAuthenticationUseCase · IUserManagementUseCase<br/>IMetricUseCase · IHealthCheckUseCase · IAlertUseCase<br/>IResourceUseCase&lt;T&gt; · IDashboardUseCase · IRetentionUseCase"]
    RP["repositories/<br/>ITenantRepository&lt;T&gt; · IMetricRepository<br/>IHealthCheckResultRepository · IUserRepository · IRefreshTokenRepository"]
    GW["gateways/<br/>ITokenService · IPasswordHasher · ISecretGenerator<br/>INotifier · IHttpProber"]
    ST["storages/<br/>ISnapshotStorage · ISnapshotable"]
  end

  subgraph Application["application/"]
    UC["usecases/<br/>AuthenticationService · UserManagementService<br/>MetricService · HealthCheckService · AlertService<br/>ResourceService&lt;T&gt; · DashboardService · RetentionService"]
    BS["services/BootstrapService"]
    DTO["dtos/<br/>Principal · TokenResponse · UserDto · PushMetricRequest<br/>RecordResultRequest · AlertFilter · DashboardDto …"]
  end

  subgraph Domain["domain/ (framework free)"]
    ENT["entities/<br/>MonitoredResource · MetricDefinition · Metric · HealthCheck<br/>HealthCheckResult · AlertRule · Alert · NotificationChannel · User · RefreshToken"]
    DS["services/<br/>ThresholdEvaluator · HealthEvaluator · validators<br/>AccessPolicy · PasswordPolicy"]
    TY["types/ · enumerations/ · exceptions/"]
  end

  subgraph Persistence["persistence/ (driven adapters)"]
    REPO["repositories/<br/>MemoryTenantRepository&lt;T&gt; · MemoryMetricRepository<br/>MemoryHealthCheckResultRepository · MemoryUserRepository"]
    STO["storages/<br/>JsonFileSnapshotStorage · MemorySnapshotStorage"]
    MAP["mappers/ · records/"]
  end

  subgraph Infrastructure["infrastructure/"]
    CFG["configuration/<br/>MonitoringConfig · loadConfig (file → env → VCAP)"]
    SECI["security/<br/>Hs256TokenService · XsuaaTokenVerifier (RS256)<br/>Pbkdf2PasswordHasher · SecureSecretGenerator"]
    CLI["clients/<br/>HttpNotifier · HttpProber"]
    WRK["workers/<br/>SnapshotWorker · EvaluationWorker · ProbeWorker · RetentionWorker"]
    DI["container.d (composition root)"]
  end

  UI -->|"JWT"| AR
  UI -->|"REST / OData (local)"| REST
  Agent -->|"POST /metrics, /checks/{id}/results"| REST
  AR -->|"forwarded XSUAA JWT"| REST
  AR --> OData
  REST --> Sec
  OData --> Sec
  REST --> UCP
  OData --> UCP
  UCP -.implemented by.-> UC
  UC --> DS
  UC --> ENT
  UC --> RP
  UC --> GW
  REPO -.implements.-> RP
  REPO --> MAP
  REPO -.implements.-> ST
  STO -.implements.-> ST
  SECI -.implements.-> GW
  CLI -.implements.-> GW
  WRK --> UCP
  DI --> UC
  DI --> REPO
  DI --> SECI
  DI --> CLI
  DI --> CFG
```

Dependency rule: arrows point inwards. `domain/` imports nothing outside the domain;
`application/` depends only on `domain/` and `ports/`; only `container.d` names concrete adapters.

## 2. Class diagram — domain entities

```mermaid
classDiagram
  direction LR

  class TenantScoped {
    <<mixin>>
    +Id id
    +TenantId tenantId
    +long createdAt
    +long updatedAt
    +UserId createdBy
  }

  class MonitoredResource {
    +string name
    +ResourceType resourceType
    +ResourceState state
    +CheckStatus health «derived»
    +long healthChangedAt
    +string url, runtime, region, subaccount
    +int instanceCount
    +string[] tags
    +long lastSeenAt
  }

  class MetricDefinition {
    +string name «unique»
    +string displayName
    +MetricCategory category
    +MetricUnit unit
    +AggregationMethod aggregation
    +bool isCustom
    +bool isEnabled
  }

  class Metric {
    +MonitoredResourceId resourceId
    +MetricDefinitionId definitionId
    +string name
    +double value
    +MetricUnit unit
    +MetricCategory category
    +string[string] labels
    +long timestamp
  }

  class HealthCheck {
    +MonitoredResourceId resourceId
    +string name «unique per resource»
    +CheckType checkType
    +bool isEnabled
    +int intervalSeconds
    +string url, httpMethod, expectedStatus
    +string expectedResponseContains
    +double warningThreshold, criticalThreshold
    +ThresholdOperator thresholdOperator
    +NotificationChannelId[] channelIds
    +CheckStatus lastStatus «runtime»
    +long lastRunAt «runtime»
    +isProbeable() bool
    +isDue(now) bool
  }

  class HealthCheckResult {
    +HealthCheckId checkId
    +MonitoredResourceId resourceId
    +CheckStatus status
    +double value
    +string message
    +int responseTimeMs
    +int httpStatusCode
    +long executedAt
    +ResultOrigin origin
  }

  class AlertRule {
    +string name
    +string metricName
    +MonitoredResourceId resourceId «empty = all»
    +ThresholdOperator operator_
    +AggregationMethod aggregation
    +bool warningEnabled / criticalEnabled
    +double warningThreshold / criticalThreshold
    +int evaluationPeriodSeconds
    +int consecutiveBreaches
    +bool autoResolve
    +NotificationChannelId[] channelIds
    +appliesTo(resource) bool
  }

  class Alert {
    +AlertSource source
    +AlertRuleId ruleId
    +HealthCheckId checkId
    +MonitoredResourceId resourceId
    +AlertSeverity severity
    +AlertState state
    +double currentValue, thresholdValue
    +int occurrences
    +long triggeredAt, lastSeenAt
    +acknowledge(user, now)
    +resolve(user, now)
    +isActive() bool
  }

  class NotificationChannel {
    +string name
    +ChannelType channelType
    +ChannelState state
    +string[] emailRecipients
    +string url
    +string secret «write-only»
    +AlertSeverity minSeverity
    +string lastError «runtime»
  }

  class User {
    +string userName
    +string passwordHash «never exposed»
    +UserRole[] roles
    +bool isActive
    +int failedLogins
    +long lockedUntil
  }

  class RefreshToken {
    +UserId userId
    +string tokenHash «SHA-256»
    +long expiresAt
    +bool revoked
    +RefreshTokenId replacedBy
  }

  TenantScoped <|.. MonitoredResource
  TenantScoped <|.. MetricDefinition
  TenantScoped <|.. Metric
  TenantScoped <|.. HealthCheck
  TenantScoped <|.. HealthCheckResult
  TenantScoped <|.. AlertRule
  TenantScoped <|.. Alert
  TenantScoped <|.. NotificationChannel
  TenantScoped <|.. User
  TenantScoped <|.. RefreshToken

  MonitoredResource "1" o-- "*" HealthCheck : checks
  MonitoredResource "1" o-- "*" Metric : data points
  MetricDefinition "0..1" <.. "*" Metric : enriches (by name)
  HealthCheck "1" o-- "*" HealthCheckResult : history
  AlertRule "*" ..> "0..1" MonitoredResource : targets
  AlertRule "*" ..> "*" NotificationChannel : notifies
  HealthCheck "*" ..> "*" NotificationChannel : notifies
  Alert "*" --> "0..1" AlertRule : raised by
  Alert "*" --> "0..1" HealthCheck : raised by
  Alert "*" --> "1" MonitoredResource : concerns
  User "1" o-- "*" RefreshToken : sessions
```

## 3. Class diagram — use cases, ports and security

```mermaid
classDiagram
  direction TB

  class IMetricUseCase {
    <<interface>>
    +push(principal, PushMetricRequest) Metric
    +pushBatch(principal, PushMetricRequest[]) BatchResult
    +query(principal, MetricQuery) Page~Metric~
    +summary(principal, resourceId, name, from, to) MetricSummary
    +latest(principal, resourceId) Metric[]
  }
  class IHealthCheckUseCase {
    <<interface>>
    +record(principal, checkId, RecordResultRequest) HealthCheckResult
    +results(principal, checkId, limit) HealthCheckResult[]
    +runNow(principal, checkId) HealthCheckResult
    +runDue() size_t
  }
  class IAlertUseCase {
    <<interface>>
    +list / get / acknowledge / resolve / remove
    +evaluateNow(principal) size_t
    +evaluateMetric(tenant, resource, name) size_t
    +evaluateAll() size_t
    +raiseForCheck(check, result)
    +resolveForCheck(check)
  }
  class IAuthenticationUseCase {
    <<interface>>
    +login(LoginRequest) TokenResponse
    +refresh(RefreshRequest) TokenResponse
    +logout(principal, refreshToken, everywhere)
    +authenticate(bearer) Principal
    +changePassword(principal, request)
  }

  class MetricService
  class HealthCheckService
  class AlertService {
    -int[string] breachCounts
    -notify(alert, channelIds)
  }
  class AuthenticationService
  class ResourceService~T~ {
    -ReferenceCheck checkReferences
    -RemoveHook beforeRemove
  }

  IMetricUseCase <|.. MetricService
  IHealthCheckUseCase <|.. HealthCheckService
  IAlertUseCase <|.. AlertService
  IAuthenticationUseCase <|.. AuthenticationService

  MetricService --> IAlertUseCase : evaluateMetric
  HealthCheckService --> IAlertUseCase : raise / resolve
  HealthCheckService --> IHttpProber
  AlertService --> INotifier
  AlertService --> ThresholdEvaluator
  HealthCheckService --> HealthEvaluator

  class ITokenService {
    <<interface>>
    +issue(TokenClaims) string
    +verify(token, now, out claims, out error) bool
  }
  class Hs256TokenService
  class XsuaaTokenVerifier
  ITokenService <|.. Hs256TokenService
  ITokenService <|.. XsuaaTokenVerifier
  AuthenticationService --> ITokenService : local + external[]
  AuthenticationService --> IPasswordHasher
  class IPasswordHasher {
    <<interface>>
  }
  class Pbkdf2PasswordHasher
  IPasswordHasher <|.. Pbkdf2PasswordHasher

  class IHttpProber {
    <<interface>>
    +probe(method, url, timeout) ProbeOutcome
  }
  class HttpProber
  IHttpProber <|.. HttpProber
  class INotifier {
    <<interface>>
    +deliver(channel, alert) DeliveryResult
  }
  class HttpNotifier
  INotifier <|.. HttpNotifier

  class ThresholdEvaluator {
    <<domain service>>
    +breaches()
    +aggregate()
    +evaluate()
  }
  class HealthEvaluator {
    <<domain service>>
    +statusMatches()
    +evaluate()
    +evaluateValue()
    +worst()
  }
```

## 4. Sequence — login, authenticated request, refresh

```mermaid
sequenceDiagram
  autonumber
  actor U as User
  participant UI as Fiori app (session.js)
  participant AC as AuthController
  participant AS as AuthenticationService
  participant RA as RequestAuthenticator
  participant C as any controller

  U->>UI: user name + password
  UI->>AC: POST /api/v1/auth/login
  AC->>AC: RateLimiter.allow(client)
  AC->>AS: login(request)
  AS->>AS: find user, PBKDF2 verify (dummy hash if unknown)
  AS->>AS: lock after 5 failures / reset counter
  AS-->>AC: access JWT (HS256, 15 min) + refresh token (stored as SHA-256)
  AC-->>UI: 200 {access_token, refresh_token, user}
  UI->>UI: sessionStorage, Authorization header for REST + OData model
  UI->>C: GET /api/v1/dashboard (Bearer)
  C->>RA: require(req)
  RA->>AS: authenticate(token)
  AS->>AS: verify alg, signature, exp/nbf, iss, aud — user still active?
  AS-->>RA: Principal(tenant, scopes)
  C-->>UI: 200 DashboardDto
  Note over UI: 60 s before expiry (or on a 401)
  UI->>AC: POST /auth/refresh {refreshToken}
  AC->>AS: refresh → rotate (old revoked, replacedBy = new)
  AS-->>UI: new token pair
  Note over AS: a revoked token presented again → all sessions of the user are revoked
```

## 5. Sequence — metric push and rule evaluation

```mermaid
sequenceDiagram
  autonumber
  actor A as Agent
  participant MC as MetricController
  participant MS as MetricService
  participant MR as IMetricRepository
  participant AL as AlertService
  participant TE as ThresholdEvaluator
  participant N as INotifier

  A->>MC: POST /metrics/batch [points]
  MC->>MC: parse items (malformed → per-index error)
  MC->>MS: pushBatch(principal[Ingest], requests)
  loop each point
    MS->>MS: resource exists? definition enabled? enrich unit/category, validate
    MS->>MR: append(point)
  end
  loop each touched (resource, name)
    MS->>AL: evaluateMetric(tenant, resource, name)
    AL->>MR: window(resource, name, now − period, now)
    AL->>TE: aggregate + evaluate(value, rule)
    alt breached and breachCount ≥ consecutiveBreaches
      alt active alert for rule × resource
        AL->>AL: occurrences++, escalate severity?
        opt escalated
          AL->>N: deliver(channel, alert)
        end
      else
        AL->>AL: new Alert(open)
        AL->>N: deliver(channel, alert) if severity ≥ channel.minSeverity
      end
    else not breached
      AL->>AL: reset counter — autoResolve → resolve(system)
    end
  end
  MS-->>A: {accepted, rejected, errors[]}
```

## 6. Sequence — active health probe

```mermaid
sequenceDiagram
  autonumber
  participant W as ProbeWorker (timer)
  participant HS as HealthCheckService
  participant P as HttpProber
  participant HE as HealthEvaluator
  participant R as repositories
  participant AL as AlertService

  W->>HS: runDue() (skipped while the previous run is busy)
  loop each enabled availability/customHttp check with lastRunAt + interval ≤ now
    HS->>HS: host in probeAllowedHosts? (else critical, no request)
    HS->>P: probe(method, url, timeout)
    P-->>HS: ProbeOutcome(reached, status, ms, body ≤ 64 KiB)
    HS->>HE: evaluate(check, outcome) → ok | warning | critical
    HS->>R: append result — update check runtime state
    HS->>R: resource.health = worst(enabled checks)
    alt status warning/critical
      HS->>AL: raiseForCheck
    else ok after failing
      HS->>AL: resolveForCheck
    end
  end
```

## 7. State machines — alert and resource health

```mermaid
stateDiagram-v2
  [*] --> open : rule breached / check failing
  open --> acknowledged : acknowledge (Write)
  open --> resolved : resolve (Write) / auto-resolve (system)
  acknowledged --> resolved : resolve / auto-resolve
  open --> open : repeated breach (occurrences++, escalate)
  acknowledged --> acknowledged : repeated breach
  resolved --> [*] : purged after alertRetentionDays
```

```mermaid
stateDiagram-v2
  [*] --> unknown : resource created / no enabled checks
  unknown --> ok
  ok --> warning
  ok --> critical
  warning --> critical
  critical --> warning
  warning --> ok
  critical --> ok
  note right of critical : health = worst(lastStatus of enabled checks)
```

## 8. Deployment diagram

```mermaid
flowchart TB
  subgraph BTP["SAP BTP Cloud Foundry (mta.yaml)"]
    AR["monitoring-approuter<br/>@sap/approuter · resources/ = frontend"]
    SRV["monitoring-srv<br/>binary_buildpack · neko-monitoring-service :8080"]
    XS[("monitoring-xsuaa<br/>xsuaa / application")]
    UPS[("monitoring-config<br/>user-provided: jwtSecret, adminPassword …")]
  end
  Browser["Browser"] -->|HTTPS| AR
  AR -->|"destination monitoring-srv<br/>forwardAuthToken"| SRV
  AR --- XS
  SRV --- XS
  SRV --- UPS
  SRV -->|"HTTP probes (allowlist)"| Targets["Monitored endpoints"]
  SRV -->|"webhook / Slack"| Hooks["Notification targets"]
  Agents["Agents"] -->|"Bearer (XSUAA client credentials or local agent user)"| AR

  subgraph K8s["Kubernetes (k8s/)"]
    POD["Deployment cloud-monitoring (1 replica)<br/>image neko-platform/cloud-monitoring:2.0.0"]
    PVC[("PVC cloud-monitoring-data<br/>/app/data snapshots")]
    SEC[("Secret cloud-monitoring-secrets")]
    POD --- PVC
    POD --- SEC
  end
```
