# UML Diagrams — Translation Hub

## Domain model

```mermaid
classDiagram
    class TranslationProject {
        name
        projectType
        sourceLanguage
        targetLanguages[]
        provider
        domainName
        status
        completionPercent
    }
    class ProjectText {
        name : key
        sourceText
        textType
        maxLength
        status
    }
    class ProjectFile {
        name : path
        fileType
        targetPattern
        content
    }
    class CompanyMltr {
        name
        status
        sourceLanguage
        targetLanguages[]
    }
    class MltrFile {
        sourceLanguage
        targetLanguage
        units[]
    }
    class TextTranslation {
        language
        text
        provider
        qualityScore
        postEdited
        reviewed
    }
    class GlossaryEntry {
        sourceLanguage
        targetLanguage
        sourceTerm
        targetTerm
        domainName
        mandatory
    }
    class TranslationJob {
        jobType
        status
        provider
        statusMessage
    }
    TranslationProject "1" *-- "*" ProjectText
    TranslationProject "1" *-- "*" ProjectFile
    ProjectFile "0..1" o-- "*" ProjectText
    TranslationProject "*" --> "0..1" CompanyMltr
    CompanyMltr "1" *-- "*" MltrFile
    ProjectText "1" *-- "*" TextTranslation : one per language
    TranslationJob "*" --> "0..1" TranslationProject
    GlossaryEntry ..> TextTranslation : applied to
```

## Tenants and access

```mermaid
classDiagram
    class Tenant {
        id
        plan
        status
        maxProjects
        maxTexts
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
        defaultProvider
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
    application --> driven[ports: repositories, storages, translation engine, credentials, clock, audit]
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
    participant H as TranslationHost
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

## Translate a project

```mermaid
sequenceDiagram
    actor U as Translator
    participant A as Console / OData / REST
    participant P as Projects use case
    participant T as Translator service
    participant G as ITranslationProviderGateway
    participant R as Repositories
    U->>A: translate project
    A->>P: translate(tenant, id, force, caller)
    P->>P: scope Write, project not archived
    P->>R: texts and glossary of the tenant
    loop text and language without a reviewed translation
        P->>P: look in the company MLTR of the project; if found, the engine is not asked
        P->>T: translate(text)
        T->>T: glossary terms become placeholders
        T->>G: translate
        T->>T: insert the terms, estimate the quality
    end
    P->>R: save texts and progress
    A-->>U: project with its progress, audit entry
```
