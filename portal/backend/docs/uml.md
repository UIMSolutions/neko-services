# UIM Portal: UML

## Components

```mermaid
flowchart LR
  subgraph Presentation
    Web[WebController<br/>Diet + tabler + htmx]
    Rest[RestController /api/v1]
    Health[HealthController]
  end
  subgraph Application
    Auth[AuthenticateUser]
    Sites[ManageSites]
    Roles[ManageRoles]
    Users[ManageUsers]
    Files[ManageFiles]
    Boot[bootstrapPortal]
  end
  subgraph Ports
    IUC[[IAuthenticate / IManage*]]
    IRepo[[IRepository T,Id]]
    IBlob[[IBlobStorage]]
    IHash[[IPasswordHasher]]
  end
  subgraph Domain
    Ent[Site, Role, User, StoredFile]
    Svc[effectiveRights, keepsAnAdministrator, validators]
  end
  subgraph Persistence
    Mem[MemoryRepository]
    Json[JsonFileRepository]
    FsBlob[FileSystemBlobStorage]
    MemBlob[MemoryBlobStorage]
  end
  subgraph Infrastructure
    Cfg[AppConfig]
    Pbk[Pbkdf2PasswordHasher]
    Jwt[JwtService]
    Ctr[Container]
  end
  Web --> IUC
  Rest --> IUC
  Rest --> Jwt
  IUC -.implemented by.-> Auth & Sites & Roles & Users & Files
  Application --> IRepo & IBlob & IHash
  Application --> Domain
  Mem & Json -.implement.-> IRepo
  FsBlob & MemBlob -.implement.-> IBlob
  Pbk -.implements.-> IHash
  Ctr --> Application & Persistence
```

## Domain classes

```mermaid
classDiagram
  class User {
    UserId id
    string username
    string displayName
    string email
    string passwordHash
    RoleId[] roleIds
    string locale
    bool active
  }
  class Role {
    RoleId id
    string name
    Right[] rights
    bool system
    has(Right) bool
    setRights(Right[])
  }
  class Site {
    SiteId id
    string name
    string slug
    SiteStatus status
    int publishedVersion
  }
  class StoredFile {
    FileId id
    string name
    string folder
    string contentType
    ulong size
    string sha256
    UserId ownerId
    string storageKey
  }
  class Principal {
    UserId id
    Right[] rights
    can(Right) bool
    require(Right)
  }
  class Right {
    <<enumeration>>
    dashboard.view
    sites.read/write/publish/delete
    files.read/write/delete
    roles.read/write
    users.read/write
  }
  User "*" --> "*" Role : roleIds
  Role --> "*" Right
  StoredFile --> User : owner
  Principal ..> Right : effectiveRights(roles, user.roleIds)
```

## Sequence: changing a role's rights

```mermaid
sequenceDiagram
  actor Admin
  participant W as WebController
  participant R as ManageRoles
  participant D as domain services
  participant Repo as IRoleRepository
  Admin->>W: POST /roles/:id (_csrf, rights[])
  W->>W: session → Principal, check CSRF
  W->>R: update(principal, id, RoleInput)
  R->>R: require(roles.write), caller holds every new right?
  R->>D: keepsAnAdministrator(users, roles')
  D-->>R: true
  R->>Repo: save(role)
  R-->>W: Role
  W-->>Admin: 302 /roles + flash "Saved."
```

## Web shell states

```mermaid
stateDiagram-v2
  [*] --> Expanded
  Expanded --> Rail: toggle left / "["
  Rail --> Expanded: toggle left / "["
  state "Right panel" as RP {
    [*] --> Open
    Open --> Hidden: toggle right / "]"
    Hidden --> Open: toggle right / "]"
  }
  note right of Expanded: < 992px both sidebars are drawers (left-open / right-open), Esc closes them
```
