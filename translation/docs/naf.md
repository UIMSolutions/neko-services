# NAF v4 Architecture Description — Translation Hub

> NATO Architecture Framework v4 description of the UIM Platform Translation Hub 2.0, modelled on SAP Translation Hub.

## 1. Grid coverage

| View | Viewpoints | Section |
|---|---|---|
| Concepts | C1 Capability Taxonomy, C2 Enterprise Vision | §2 |
| Service Specifications | S1 Service Taxonomy, S3 Interfaces, S5 States | §3 |
| Logical | L2 Scenario, L7 Data Model, L8 Constraints | §4 |
| Physical Resources | P1 Resource Types, P2 Resource Structure | §5 |
| Architecture Metadata | A3 Decisions, A7 Standards | §6 |

## 2. Concepts

### C1 — Capability taxonomy

```
Translation Hub
├── C1.1  Translation        texts and documents, on request or as background jobs
├── C1.2  Projects           source texts with keys, target languages, progress, review
├── C1.3  Glossary           company terms, mandatory or preferred, per language pair and subject area
├── C1.4  Insight            key figures, estimated quality, notifications, central search, audit log
├── C1.5  Administration     tenants with plans and quotas, users, roles, built-in login or XSUAA
├── C1.6  Data               backup and restore, export and import (JSON, YAML, CSV, .properties)
├── C1.7  Company MLTR       own translations from XLIFF files, used before every other provider
├── C1.8  Files              software files of projects, post-editing and review, translated files as ZIP
└── C1.9  SAP APIs           software and document translation as in SAP Translation Hub
```

### C2 — Enterprise vision

| Aspect | Description |
|---|---|
| Mission | Let organizations translate their software consistently, with their own terms and a human review. |
| Scope | Management of translations. The translation engine is an exchangeable gateway; the included one is simulated. |
| Stakeholders | Platform operators, translators, developers, product owners, auditors |

## 3. Service specifications

### S1, S3 — Services and interfaces

| Service | REST below `/api/v1/translation` | OData v4 |
|---|---|---|
| Projects | `/projects` | `TranslationProjects` |
| Texts | `/texts` | `ProjectTexts` |
| Glossary | `/glossaries` | `GlossaryEntries` |
| Company MLTR | `/company-mltrs`, with `/{id}/files` | `CompanyMltrs`, `ActivateCompanyMltr` |
| Jobs | `/jobs`, `/process-jobs` | `TranslationJobs`, `ProcessJobs` |
| Translation | `/translate`, `/documents/translate` | `TranslateTexts`, `TranslateDocument` |
| Reference data | `/languages`, `/domains`, `/text-types`, `/providers` | `Languages` and others |
| Insight | `/statistics`, `/notifications`, `/search` | `Statistics` |
| Data | `/export`, `/import`, `/backup`, `/restore` | – |
| Administration | `/tenants`, `/users`, `/roles`, `/logs`, `/settings` | `Tenants`, `Users`, `Roles`, `LogEntries`, `Settings` |
| Software translation as SAP | `/translationhub/api/v2/*` (own root) | – |
| Document translation as SAP | `/document-translation/api/v1/*` (own root) | – |
| Login | `/auth/*` (own root) | – |
| Health | `/health`, `/health/live`, `/health/ready` (own root) | – |
| Web console | `/ui/*` (own root; not in the program `service`; the only service in desktop mode) | – |

### S5 — States

```mermaid
stateDiagram-v2
    state "Project" as P {
        [*] --> draft: create
        draft --> active: activate, or first translation
        active --> inProgress: some texts translated
        inProgress --> completed: all texts translated
        completed --> inProgress: text added or changed
        completed --> archived: archive (from every state)
        archived --> active: reopen
    }
    state "Job" as J {
        state "completed" as done
        [*] --> pending: submit
        pending --> processing: worker
        processing --> done: success
        processing --> failed: error, kept in the job
        pending --> cancelled: cancel
        failed --> pending: retry
        cancelled --> pending: retry
    }
    state "Translation in a project with post-editing" as T {
        [*] --> inPostEditing: translate or change
        inPostEditing --> inReview: finish post-editing
        inReview --> reviewed: confirm
        inReview --> inPostEditing: send back
        reviewed --> inPostEditing: send back
    }
    state "Company MLTR" as M {
        state "draft" as md
        state "active" as ma
        [*] --> md: create
        md --> ma: activate, files are consistent
        ma --> md: file added or removed
    }
```

## 4. Logical view

### L2 — Scenarios

```mermaid
flowchart LR
    subgraph server [Server mode]
      b[Browser] --> ar[Approuter, XSUAA<br/>on SAP BTP] --> s[Translation Hub]
      b -->|built-in login| s
      p[Programs] -->|REST, OData v4 with a token| s
      c[Command line client] -->|typed REST| s
      s --> db[(file, sqlite, postgres, mongodb, memory)]
    end
    subgraph desktop [Desktop mode, one process]
      w[Window, WebKitGTK] -->|loopback, one-time key| d[Translation Hub]
      d --> u[(sqlite or file of the user)]
    end
```

### L7 — Data model

| Entity | Relationships |
|---|---|
| Translation project | owns texts; has one source and several target languages, a provider and a subject area |
| Project text | belongs to a project; holds one translation per target language, with quality and review |
| Project file | belongs to a project of the type file; its texts belong to it, too |
| Company MLTR | owns XLIFF files with units of one language pair; used by projects |
| Glossary entry | term of a language pair, for one subject area or all |
| Translation job | translates a project, a list of texts or a document |
| Tenant | owns all of the above and its users, roles, log entries and settings; has a plan |

### L8 — Constraints

- A project name is unique in the tenant, a text key in its project, a glossary term per language pair and subject area.
- Archived projects are read-only. A project with an open job cannot be deleted.
- The source language is fixed once a project has texts. A changed source text loses its translations.
- Reviewed translations are not replaced by the machine.
- A company MLTR has one source language and is used only while it is active; one that a project uses cannot be deleted.
- Names in uploaded files cannot leave their folder; office files are unpacked up to 100 MiB.
- Quotas of the plan apply to projects, texts and users.
- The tenant comes from the token; suspended tenants are refused, also in running sessions.

## 5. Physical resources

### P1, P2 — Resource types and structure

| Resource | Details |
|---|---|
| Server process | `neko-translation-server`: console, texts and API; HTTP (port 8096), HTTPS or both (8443), on 127.0.0.1 unless configured |
| Service process | `neko-translation-service`: the same without the console |
| Client | `neko-translation-cli`: REST client without storage and business logic |
| Library | for other D programs; also holds the typed client |
| Desktop process | `neko-translation-desktop`, built with WebKitGTK; window in the main thread, service in a second thread |
| Storage | memory; file and sqlite (one process); postgres; mongodb |
| Image | `Containerfile` and `Dockerfile`: Debian 13, server or service, user 999, data in `/data` |
| Kubernetes | `cloud-translation`: ConfigMap, Secret, Deployment (one replica), Service, PersistentVolumeClaim |
| SAP BTP | `manifest.yml`: image, approuter, XSUAA and PostgreSQL instances |
| Flatpak | `io.github.UIMSolutions.Translation`, GNOME runtime, no network, access to the download folder |

## 6. Architecture metadata

### A3 — Decisions

| ID | Decision | Rationale |
|---|---|---|
| AD-1 | Hexagonal layers; REST and OData share one engine | the same validation, scopes and errors on both interfaces |
| AD-2 | Translation engines behind one gateway port | a real engine replaces the simulated one without a change to the use cases |
| AD-3 | Glossary terms are replaced by placeholders before the engine is called | no engine can change a mandatory term |
| AD-4 | Built-in login next to XSUAA | the service also runs outside SAP BTP |
| AD-5 | Tenant registry in the provider tenant `default` | onboarding needs no extra service |
| AD-6 | One code base, one build configuration per program | the same use cases and console; the desktop leaves out login, REST and OData |
| AD-7 | Console rendered by the service, with htmx | no build step and no second language model; texts come from one catalogue |
| AD-8 | Document storage port with five adapters | a backup moves the data from one to another |
| AD-9 | Texts, templates and static files compiled in | one file to deploy; works with a read-only file system |
| AD-10 | The REST contract is a `vibe.web.rest` interface for clients; the server answers with the engine shared with OData | typed clients, while query options, PATCH and scopes stay the same on both interfaces; tests call a running service through the interface |
| AD-11 | Liveness does not depend on the storage, readiness does | a failed database must not restart all processes |
| AD-12 | Inner layers import neither vibe.d nor the framework; a test reads all imports | the rules hold without a review |
| AD-13 | The SAP APIs are controllers over the same use cases | their paths, error codes and limits stay out of the inner layers |

### A7 — Standards

OData v4, JWT (RFC 7519; HS256 and RS256), BCP 47 language tags, PBKDF2, NATO member languages and Japanese (ISO 639).
