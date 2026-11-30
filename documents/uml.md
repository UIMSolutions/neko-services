# UML — NEKO Document Management Service 2.0

Diagrams in Mermaid. Companion documents: [README.md](README.md) · [nafv4.md](nafv4.md).

1. [Component diagram](#1-component-diagram)
2. [Layer / package diagram](#2-layer--package-diagram)
3. [Domain class diagram](#3-domain-class-diagram)
4. [Ports and adapters](#4-ports-and-adapters)
5. [State machines](#5-state-machines)
6. [Sequence diagrams](#6-sequence-diagrams)
7. [Deployment diagram](#7-deployment-diagram)

---

## 1. Component diagram

```mermaid
flowchart LR
  user([Browser / Fiori 3 UI])
  ext([Link recipient])
  client([API / OData client])

  subgraph BTP["SAP BTP Cloud Foundry (optional)"]
    approuter[Approuter<br/>xs-app.json]
    xsuaa[(XSUAA)]
  end

  subgraph SRV["documents-srv (D / vibe.d)"]
    rest[REST /api/v1]
    odata[OData v4<br/>/odata/v4/documents]
    web[Static Fiori app]
    auth[RequestAuthenticator<br/>JWT HS256 · XSUAA RS256]
    uc[Use cases]
    access[AccessContext<br/>PermissionResolver]
    repo[(In-memory repositories)]
    snap[(JSON snapshots)]
    content[(Content store<br/>one file per version)]
    workers[Workers<br/>snapshot · maintenance]
  end

  user --> approuter --> rest
  approuter -. login .-> xsuaa
  user -->|local mode| web
  user -->|local mode| rest
  ext -->|token link| rest
  client --> odata
  rest --> auth
  odata --> auth
  auth --> uc
  uc --> access
  uc --> repo
  uc --> content
  workers --> repo
  repo <--> snap
```

---

## 2. Layer / package diagram

```mermaid
flowchart TB
  subgraph presentation["presentation"]
    http["http<br/>controllers · support · security"]
    od["odata<br/>model · query · service"]
    wb["web<br/>FrontendController"]
  end
  subgraph ports["ports"]
    pu["usecases<br/>IRepositoryUseCase … IMaintenanceUseCase"]
    pr["repositories<br/>ITenantRepository!T · IShareRepository · IUserRepository"]
    ps["storages<br/>ISnapshotStorage · IContentStore"]
    pg["gateways<br/>ITokenService · IPasswordHasher · ISecretGenerator"]
  end
  subgraph application["application"]
    dto["dtos"]
    svc["services<br/>AccessContext · CascadeService · BootstrapService"]
    ucs["usecases<br/>Repository · Folder · Document · Version · Share<br/>Permission · Favorite · Dashboard · Maintenance<br/>Authentication · UserManagement"]
  end
  subgraph domain["domain (no framework)"]
    ent["entities"]
    typ["types"]
    enu["enumerations"]
    dsv["services<br/>AccessPolicy · resolvePermission · naming · validators"]
    exc["exceptions"]
  end
  subgraph persistence["persistence"]
    mem["repositories<br/>MemoryTenantRepository!T"]
    sto["storages<br/>JsonFileSnapshotStorage · FileContentStore"]
  end
  subgraph infrastructure["infrastructure"]
    cfg["configuration"]
    sec["security<br/>Hs256TokenService · XsuaaTokenVerifier · Pbkdf2PasswordHasher"]
    wrk["workers"]
    ctr["container (composition root)"]
  end

  presentation --> ports
  presentation --> dto
  ucs --> ports
  ucs --> svc
  application --> domain
  ports --> domain
  persistence -. implements .-> pr
  persistence -. implements .-> ps
  sec -. implements .-> pg
  ctr --> persistence
  ctr --> application
  ctr --> sec
```

---

## 3. Domain class diagram

```mermaid
classDiagram
  direction LR
  class TenantScoped {
    <<mixin>>
    id
    TenantId tenantId
    long createdAt
    long updatedAt
    UserId createdBy
  }
  class Repository {
    string name
    string description
    RepositoryStatus status
    long maxFileSize
    string[] allowedFileTypes
    isWritable() bool
    allowsExtension(ext) bool
  }
  class Folder {
    RepositoryId repositoryId
    FolderId parentFolderId
    string name
    string path
  }
  class Document {
    RepositoryId repositoryId
    FolderId folderId
    string name
    ContentCategory contentCategory
    string linkUrl
    DocumentStatus status
    string[] tags
    string[string] properties
    DocumentVersionId currentVersionId
    string versionLabel
    int versionMajor
    int versionMinor
    long fileSize
    string checksum
    UserId checkedOutBy
    isLockedFor(user) bool
    versionNumber() VersionNumber
  }
  class DocumentVersion {
    DocumentId documentId
    int major
    int minor
    string label
    VersionStatus status
    string fileName
    string mimeType
    long fileSize
    string checksum
    string contentKey
  }
  class Share {
    DocumentId documentId
    ShareType shareType
    string sharedWith
    PermissionLevel permissionLevel
    ShareStatus status
    long expiresAt
    string tokenHash
    long accessCount
    effectiveStatus(now) ShareStatus
    isUsable(now) bool
  }
  class Permission {
    ResourceType resourceType
    string resourceId
    string userName
    PermissionLevel level
  }
  class Favorite {
    UserId userId
    ResourceType resourceType
    string resourceId
  }
  class User {
    string userName
    string passwordHash
    UserRole[] roles
    bool isActive
    long lockedUntil
  }
  class RefreshToken {
    UserId userId
    string tokenHash
    long expiresAt
    bool revoked
    RefreshTokenId replacedBy
  }
  class VersionNumber {
    <<value>>
    int major
    int minor
    next(majorChange) VersionNumber
    label() string
  }

  TenantScoped <|.. Repository
  TenantScoped <|.. Folder
  TenantScoped <|.. Document
  TenantScoped <|.. DocumentVersion
  TenantScoped <|.. Share
  TenantScoped <|.. Permission
  TenantScoped <|.. Favorite
  TenantScoped <|.. User
  TenantScoped <|.. RefreshToken
  Repository "1" o-- "*" Folder
  Folder "0..1" o-- "*" Folder : parent
  Repository "1" o-- "*" Document
  Folder "0..1" o-- "*" Document
  Document "1" *-- "*" DocumentVersion
  Document "1" *-- "*" Share
  Permission "*" --> "1" Repository : or Folder / Document
  Favorite "*" --> "1" Document : or Folder / Repository
  User "1" -- "*" RefreshToken
  Document ..> VersionNumber
```

### Enumerations

```mermaid
classDiagram
  direction LR
  class RepositoryStatus { <<enum>> active · inactive · archived }
  class DocumentStatus { <<enum>> draft · active · checkedOut · archived }
  class VersionStatus { <<enum>> current · superseded }
  class ContentCategory { <<enum>> file · link · reference }
  class PermissionLevel { <<enum>> none · read · write · admin · owner }
  class ShareType { <<enum>> internal · external · public }
  class ShareStatus { <<enum>> active · expired · revoked }
  class ResourceType { <<enum>> repository · folder · document }
  class UserRole { <<enum>> viewer · editor · admin }
  class Scope { <<enum>> Read · Write · Admin }
```

---

## 4. Ports and adapters

```mermaid
classDiagram
  direction TB
  class ITenantRepository~T~ {
    <<interface>>
    tryFind(tenant, id, out T) bool
    findAll(tenant) T[]
    save(T)
    remove(tenant, id) bool
    removeWhere(tenant, predicate) size_t
    tenants() TenantId[]
  }
  class IShareRepository {
    <<interface>>
    tryFindByTokenHash(hash, out Share) bool
  }
  class IContentStore {
    <<interface>>
    put(key, bytes) ContentInfo
    get(key, out bytes) bool
    remove(key)
  }
  class ISnapshotStorage {
    <<interface>>
    load(collection, out content) bool
    store(collection, content)
  }
  class ITokenService {
    <<interface>>
    issue(claims) string
    verify(token, now, out claims, out error) bool
  }
  class MemoryTenantRepository~T~
  class MemoryShareRepository
  class FileContentStore
  class MemoryContentStore
  class JsonFileSnapshotStorage
  class Hs256TokenService
  class XsuaaTokenVerifier

  ITenantRepository <|-- IShareRepository
  ITenantRepository <|.. MemoryTenantRepository
  MemoryTenantRepository <|-- MemoryShareRepository
  IShareRepository <|.. MemoryShareRepository
  IContentStore <|.. FileContentStore
  IContentStore <|.. MemoryContentStore
  ISnapshotStorage <|.. JsonFileSnapshotStorage
  ITokenService <|.. Hs256TokenService
  ITokenService <|.. XsuaaTokenVerifier

  class IVersionUseCase {
    <<interface>>
    upload(principal, UploadRequest) DocumentView
    checkOut(principal, id) DocumentView
    checkIn(principal, UploadRequest) DocumentView
    cancelCheckOut(principal, id) DocumentView
    download(principal, id, versionId) ContentDownload
    restore(principal, id, versionId, comment) DocumentView
  }
  class VersionService
  class AccessContext {
    ofRepository(r) PermissionLevel
    ofFolder(f) PermissionLevel
    ofDocument(d) PermissionLevel
    document(id) Document
    demand(actual, required, action)$
  }
  class DocumentController
  IVersionUseCase <|.. VersionService
  VersionService ..> AccessContext
  VersionService ..> IContentStore
  DocumentController ..> IVersionUseCase
```

---

## 5. State machines

### Document

```mermaid
stateDiagram-v2
  [*] --> draft : POST /documents (file)
  [*] --> active : upload / link / reference
  draft --> active : first content upload
  active --> active : new version (PUT content)
  active --> checkedOut : checkout (write)
  checkedOut --> active : checkin [+ content] (lock owner)
  checkedOut --> active : cancel-checkout (owner or admin)
  active --> archived : archive (write)
  draft --> archived : archive
  archived --> active : unarchive [has content]
  archived --> draft : unarchive [no content]
  active --> [*] : delete (admin)
  draft --> [*] : delete (admin)
  archived --> [*] : delete (admin)
```

### Share

```mermaid
stateDiagram-v2
  [*] --> active : create (admin on document)
  active --> expired : now ≥ expiresAt (read time / maintenance worker)
  active --> revoked : revoke
  expired --> [*] : delete
  revoked --> [*] : delete
  active --> [*] : delete / document deleted
```

### Refresh token

```mermaid
stateDiagram-v2
  [*] --> valid : login / refresh
  valid --> rotated : refresh (replacedBy = successor)
  valid --> revoked : logout · password change · role change
  rotated --> familyRevoked : presented again (theft detection)
  valid --> expired : now ≥ expiresAt
  rotated --> [*] : purged after 1 day
  revoked --> [*] : purged after 1 day
  expired --> [*] : purged
```

---

## 6. Sequence diagrams

### 6.1 Login and authenticated request

```mermaid
sequenceDiagram
  autonumber
  participant UI as Fiori UI (session.js)
  participant AC as AuthController
  participant AS as AuthenticationService
  participant U as IUserRepository
  participant T as Hs256TokenService
  participant RT as IRefreshTokenRepository
  UI->>AC: POST /api/v1/auth/login {userName, password}
  AC->>AC: rate limit (20/min per client)
  AC->>AS: login(LoginRequest)
  AS->>U: tryFindByUserName(tenant, name)
  AS->>AS: PBKDF2 verify (dummy hash for unknown users), lockout after 5 failures
  AS->>T: issue(claims: sub, zid, scope=[documents.Read, …], exp)
  AS->>RT: save(sha256(refreshToken))
  AS-->>UI: access_token, refresh_token, expires_in, user
  UI->>UI: sessionStorage, Authorization header for OData model
  UI->>AC: GET /api/v1/browse … (Bearer)
  Note over UI,AC: on 401 session.js calls POST /auth/refresh once (rotation) and repeats the request
```

### 6.2 Upload of a new version

```mermaid
sequenceDiagram
  autonumber
  participant UI as Fiori UI
  participant DC as DocumentController
  participant RA as RequestAuthenticator
  participant VS as VersionService
  participant AX as AccessContext
  participant CS as IContentStore
  participant R as Repositories (docs, versions)
  UI->>DC: PUT /documents/{id}/content?fileName&major (raw body)
  DC->>DC: Content-Length ≤ maxUploadBytes, else 413
  DC->>RA: require(req) → Principal
  DC->>VS: upload(principal, UploadRequest)
  VS->>AX: document(id) (404 if not readable)
  VS->>AX: demandWritable(repository), demand(write)
  VS->>VS: not archived, not locked by another user, size and extension policy
  VS->>CS: put(tenant/doc/version, bytes) → size, sha256
  alt checksum equals current version
    VS->>CS: remove(key)
    VS-->>DC: unchanged document
  else new content
    VS->>R: previous current → superseded
    VS->>R: save DocumentVersion (next major/minor)
    VS->>R: save Document (current version, size, checksum)
    VS-->>DC: DocumentView
  end
  DC-->>UI: 200 JSON
```

### 6.3 Effective permission

```mermaid
sequenceDiagram
  autonumber
  participant UC as Use case
  participant AX as AccessContext
  participant P as Permissions / Shares
  participant F as Folders
  participant PR as resolvePermission (domain)
  UC->>AX: ofDocument(d)
  AX->>F: load folder tree once per call
  AX->>AX: chain = document → folders up to root → repository
  AX->>PR: resolvePermission(baseline(scopes), chain, grantOf)
  loop each node until owner
    PR->>PR: creator of node → owner
    PR->>AX: grantOf(type, id)
    AX->>P: (first call) grants of userName + active internal shares
    PR->>PR: level = max(level, grant)
  end
  PR-->>UC: PermissionLevel
```

### 6.4 Public share link

```mermaid
sequenceDiagram
  autonumber
  participant O as Owner (UI)
  participant S as ShareService
  participant X as Recipient
  participant SC as ShareController
  O->>S: POST /shares {shareType: public}
  S->>S: demand(admin), read only, expiry ≤ maxLinkShareDays
  S->>S: token = random 32 bytes, store sha256(token)
  S-->>O: share + token + url (shown once)
  X->>SC: GET /public/shares/{token}/content (no login)
  SC->>SC: rate limit 120/min
  SC->>S: downloadShared(token)
  S->>S: find by hash, active and not expired, document has content
  S->>S: accessCount++
  S-->>X: current version (attachment, CSP sandbox)
```

---

## 7. Deployment diagram

```mermaid
flowchart TB
  subgraph CF["Cloud Foundry space"]
    subgraph AR["documents-approuter (Node.js)"]
      res["resources/ = frontend"]
    end
    subgraph BE["documents-srv (binary_buildpack)"]
      bin["neko-documents-service"]
      data[("data/ snapshots + content")]
    end
    xs[("documents-xsuaa<br/>service: xsuaa / application")]
    cfgsvc[("documents-config<br/>user-provided: jwtSecret, adminPassword, …")]
  end
  browser([Browser]) -->|HTTPS| AR
  AR -->|destination documents-srv<br/>forwardAuthToken| BE
  AR --- xs
  BE --- xs
  BE --- cfgsvc

  subgraph K8S["Kubernetes / Podman (alternative)"]
    pod["Deployment documents (1 replica, Recreate)<br/>image neko-platform/documents"]
    pvc[("PVC documents-data 20Gi → /app/data")]
    svc["Service documents :8094"]
    pod --- pvc
    svc --> pod
  end
```
