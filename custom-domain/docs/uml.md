# UML Diagrams — Custom Domain Service

## Domain model

```mermaid
classDiagram
    class CustomDomain {
        domainName
        status
        environment
        clientAuthEnabled
        isShared
    }
    class PrivateKey {
        subject
        domains[]
        algorithm
        csrPem
    }
    class Certificate {
        name
        type
        status
        certificatePem
        validFrom
        validTo
        activatedDomains[]
    }
    class TlsConfiguration {
        name
        minProtocolVersion
        maxProtocolVersion
        cipherSuites[]
        hstsEnabled
    }
    class DomainMapping {
        customRoute
        standardRoute
        mappingType
        status
    }
    class TrustedCertificate {
        subjectDn
        authMode
        validTo
    }
    class DnsRecord {
        recordType
        hostname
        value
        validationStatus
    }
    class KeyMaterial {
        sealedKey
    }
    Certificate "*" --> "1" PrivateKey
    PrivateKey "1" --> "0..1" KeyMaterial : managed
    CustomDomain "*" --> "0..1" Certificate : active
    CustomDomain "*" --> "0..1" TlsConfiguration
    CustomDomain "1" <-- "*" DomainMapping
    CustomDomain "1" <-- "*" TrustedCertificate
    CustomDomain "1" <-- "*" DnsRecord
```

## Tenants and access

```mermaid
classDiagram
    class Tenant {
        id
        plan
        status
        maxDomains
        maxCertificates
        maxUsers
    }
    class UserAccount {
        id
        passwordHash
        language
        locked
    }
    class Role {
        id
        scopes[]
    }
    class LogEntry {
        eventType
        actor
        severity
    }
    class TenantSettings {
        defaultLanguage
        expiryWarningDays
        logRetentionDays
    }
    Tenant "1" --> "0..1" TenantSettings
    Tenant "1" --> "*" UserAccount
    Tenant "1" --> "*" Role
    Tenant "1" --> "*" LogEntry
    UserAccount "*" --> "1..*" Role
```

## Components

```mermaid
flowchart LR
    subgraph presentation
      web[web: console] & rest[REST] & odata[odata] & auth[auth, health] & cli[cli: on the storage]
      webview[webview: window]
    end
    webview -->|HTTP on loopback| web
    remote[cli/remote: client program] --> typed[rest: typed interface and client]
    typed -->|HTTP| rest & auth
    web & rest & odata --> engine[ODataEngine<br/>validation, scopes]
    engine & web & rest & auth & cli --> ports[ports: use cases, services]
    ports -.implemented by.-> application
    application --> domain
    application --> driven[ports: repositories, storages, credentials, cryptography, DNS, clock, audit]
    driven -.implemented by.-> persistence
    driven -.implemented by.-> infrastructure
    persistence --> store[(memory, file, sqlite, postgres, mongodb)]
```

`composition` creates the adapters and connects them; `source/app.d` only chooses the program.

| Program | Parts of the presentation |
|---|---|
| server | web, rest, odata, auth, health, cli |
| service | rest, odata, auth, health, cli |
| desktop | webview, web, health |
| cli | cli/remote and the typed client; nothing of the other layers except data types |

## Layers

```mermaid
flowchart TB
    composition --> presentation & infrastructure & persistence & application
    presentation --> ports & domain
    infrastructure & persistence --> ports & domain
    application --> ports --> domain
```

`tests/architecture.d` checks these arrows with every test run.

## End of the service

```mermaid
sequenceDiagram
    participant O as Kubernetes, Cloud Foundry, Podman
    participant H as CustomDomainHost
    O->>H: SIGTERM
    H->>H: /health/ready answers 503
    Note over H: shutdownDelaySeconds: still answers requests
    H->>H: no new connections
    Note over H: shutdownGraceSeconds: finish running requests
    H-->>O: exit code 0
```

## Start of the desktop

```mermaid
sequenceDiagram
    participant M as Main thread (GTK)
    participant S as Server thread (vibe.d)
    M->>S: start
    S->>S: open the storage of the user, listen on a free port of 127.0.0.1
    S-->>M: address with a one-time key
    M->>S: GET /ui/enter/{key}
    S-->>M: session cookie, redirect to /ui
    Note over M,S: a second use of the key, or a request without the cookie, is refused
    M->>S: window closed: stop
    S-->>M: finished
```

## Activate a certificate

```mermaid
sequenceDiagram
    actor M as Domain manager
    participant A as OData / REST
    participant C as ManageCertificatesUseCase
    participant R as Repositories
    M->>A: ActivateCertificate(id, domains)
    A->>C: activate(tenant, id, domains, caller)
    C->>C: scope Write, chain present and valid
    C->>C: chain in order, of the key pair, covers the domains
    C->>R: domains of the tenant
    C->>R: take the domains off other certificates
    C->>R: save certificate and domains (one batch)
    C-->>A: certificate (active)
    A-->>M: 200, audit entry, notification for others
```
