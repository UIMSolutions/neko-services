# NAF v4 Architecture Description — Custom Domain Service

> NATO Architecture Framework v4 description of the UIM Platform Custom Domain Service 2.0, modelled on SAP Custom
> Domain Service.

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
Custom Domain
├── C1.1  Domains            register, activate, share; unique across all tenants
├── C1.2  Certificates       key pairs and CSRs, chains, activation, renewal, expiry tracking
├── C1.3  TLS                protocol versions, cipher suites, HTTP/2, HSTS, client authentication
├── C1.4  Routing            route mappings, DNS records with validation state
├── C1.5  Insight            key figures, notifications, central search, audit log
├── C1.6  Administration     tenants with plans and quotas, users, roles, built-in login or XSUAA
└── C1.7  Data               backup and restore, export and import (JSON, YAML, CSV)
```

### C2 — Enterprise vision

| Aspect | Description |
|---|---|
| Mission | Let organizations run applications under their own domain names with governed TLS settings. |
| Scope | The configuration of domains. Terminating TLS and issuing certificates are outside. |
| Stakeholders | Platform operators, domain managers, application owners, auditors |

## 3. Service specifications

### S1, S3 — Services and interfaces

| Service | REST below `/api/v1/custom-domain` | OData v4 entity set |
|---|---|---|
| Domains | `/domains` | `Domains` |
| Key pairs | `/keys` | `PrivateKeys` |
| Certificates | `/certificates` | `Certificates` |
| TLS configurations | `/tls-configurations` | `TlsConfigurations` |
| Route mappings | `/mappings` | `Mappings` |
| Trusted certificates | `/trusted-certificates` | `TrustedCertificates` |
| DNS records | `/dns-records` | `DnsRecords` |
| Insight | `/statistics`, `/notifications`, `/search` | `Statistics` |
| Data | `/export`, `/import`, `/backup`, `/restore` | – |
| Administration | `/tenants`, `/users`, `/roles`, `/logs`, `/settings` | `Tenants`, `Users`, `Roles`, `LogEntries`, `Settings` |
| Login | `/auth/*` (own root) | – |
| Health | `/health`, `/health/live`, `/health/ready` (own root) | – |
| Web console | `/ui/*` (own root; not in the program `service`; the only service in desktop mode) | – |

### S5 — States of a certificate

```mermaid
stateDiagram-v2
    [*] --> pending: create
    pending --> active: activate on domains (needs a valid chain)
    active --> deactivated: deactivate, or replaced on all its domains
    deactivated --> active: activate
    active --> expired: end of validity
    expired --> pending: upload the renewed chain
```

*Renew* does not change the state: it creates a successor (pending) with a new key pair.

## 4. Logical view

### L2 — Scenarios

```mermaid
flowchart LR
    subgraph server [Server mode]
      b[Browser] --> ar[Approuter, XSUAA<br/>on SAP BTP] --> s[Custom Domain]
      b -->|built-in login| s
      p[Programs] -->|REST, OData v4 with a token| s
      c[Command line client] -->|typed REST| s
      s --> db[(file, sqlite, postgres, mongodb, memory)]
    end
    subgraph desktop [Desktop mode, one process]
      w[Window, WebKitGTK] -->|loopback, one-time key| d[Custom Domain]
      d --> u[(sqlite or file of the user)]
    end
```

### L7 — Data model

| Entity | Relationships |
|---|---|
| Domain | uses a TLS configuration; has one active certificate; owns mappings, DNS records, trusted certificates |
| Certificate | belongs to a key pair; active on any number of domains |
| Mapping | leads a custom route of a domain to a standard route |
| Tenant | owns all of the above and its users, roles, log entries and settings; has a plan |

### L8 — Constraints

- A domain name belongs to one tenant; the refusal does not name the owner.
- A domain with mappings, a TLS configuration or key pair in use and an active certificate cannot be deleted.
- A certificate needs an unexpired chain to be activated. The chain must be in order, belong to the key pair and cover the domains; PEM texts with a private key are refused.
- The private key of a generated key pair is stored apart from it, bound to tenant and key pair, and deleted with it.
- Quotas of the plan apply to domains, certificates and users.
- The tenant comes from the token; suspended tenants are refused, also in running sessions.

## 5. Physical resources

### P1, P2 — Resource types and structure

| Resource | Details |
|---|---|
| Server process | `neko-custom-domain-server`: console, texts and API; port 8101, on 127.0.0.1 unless configured |
| Service process | `neko-custom-domain-service`: the same without the console |
| Client | `neko-custom-domain-cli`: REST client without storage and business logic |
| Library | for other D programs; also holds the typed client |
| Desktop process | `neko-custom-domain-desktop`, built with WebKitGTK; window in the main thread, service in a second thread |
| Storage | memory; file and sqlite (one process); postgres; mongodb |
| Image | `Containerfile` and `Dockerfile`: Debian 13, server or service, user 999, data in `/data` |
| Kubernetes | `cloud-custom-domain`: ConfigMap, Secret, Deployment (one replica), Service, PersistentVolumeClaim |
| SAP BTP | `manifest.yml`: image, approuter, XSUAA and PostgreSQL instances |
| Flatpak | `io.github.UIMSolutions.CustomDomain`, GNOME runtime, no network, access to the download folder |

## 6. Architecture metadata

### A3 — Decisions

| ID | Decision | Rationale |
|---|---|---|
| AD-1 | Hexagonal layers; REST and OData share one engine | the same validation, scopes and errors on both interfaces |
| AD-2 | Private keys are never accepted or answered. With `CUSTOM_DOMAIN_KEY_SECRET` the service generates key pairs and keeps the private key encrypted (AES-256-GCM); only the command `tls-files` on the computer itself writes it | as in SAP Custom Domain Service; without the secret the service holds no private key |
| AD-3 | Notifications are computed on request | no stale copies; the client keeps the read state |
| AD-4 | Built-in login next to XSUAA | the service also runs outside SAP BTP |
| AD-5 | Tenant registry in the provider tenant `default` | onboarding needs no extra service |
| AD-6 | One code base, one build configuration per program | the same use cases and console; the desktop leaves out login, REST and OData |
| AD-7 | Console rendered by the service, with htmx | no build step and no second language model; texts come from one catalogue |
| AD-8 | Document storage port with five adapters | a backup moves the data from one to another |
| AD-9 | Texts, templates and static files compiled in | one file to deploy; works with a read-only file system |
| AD-10 | The REST contract is a `vibe.web.rest` interface for clients; the server answers with the engine shared with OData | typed clients, while query options, PATCH and scopes stay the same on both interfaces; tests call a running service through the interface |
| AD-11 | Liveness does not depend on the storage, readiness does | a failed database must not restart all processes |
| AD-12 | Inner layers import neither vibe.d nor the framework; a test reads all imports | the rules hold without a review |

### A7 — Standards

OData v4, JWT (RFC 7519; HS256 and RS256), X.509 and PEM, HSTS (RFC 6797), PBKDF2, NATO member languages and Japanese (ISO 639).
