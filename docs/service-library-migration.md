# Service library migration — phase 1

Baseline: neko-services 5a5501d06e7c6c1929900cb64b15fa6e689a7745; uim-framework main 60c5a20cb7958c4cbf3449cc161250a271699ef1 (released v26.12.3 contains the service subpackage). Foundation v0.2.0 and Domains v0.2.3 are published releases.

## Findings

The base package now registers a local service subpackage. Backend consumers must refer to the **base repository directory**, and not a registry version or the service subdirectory. Do not remove the restored library until its remaining consumers and behavioral tests are migrated.

The local service/source/neko/service tree has 285 D modules, each with a matching relative file path in Framework main's service/source/uim/service (295 files); these paths alone do not prove semantic equivalence. A sample of 15 files matches Framework v26.12.3 byte-for-byte after replacing the namespace neko.service with uim.service: package.d, domain/types/ids/tenant.d, domain/mixins/id.d, domain/ports/repositories/repository.d, helpers/json.d, infrastructure/security/context.d, infrastructure/security/rs256.d, application/services/documents.d, presentation/odata/model.d, presentation/odata/engine.d, presentation/gui/package.d, presentation/cli/package.d, infrastructure/configuration/loader.d, ports/services/context.d and ports/storages/documents.d.

## Migration matrix

| Concern | Existing candidate | Action / acceptance |
|---|---|---|
| Generic identifiers and value semantics | uim-foundation:types; framework service ID templates | Map nominal IDs without changing representations; test leading zeros, invalid IDs, cross-domain type separation. |
| Generic repository, store, use case, logging/configuration | uim-framework:service (uim.service.*) | Replace duplicate generic imports in one consumer at a time; require compile, storage roundtrip, configuration precedence tests. |
| Service domain entities and IDs | uim-domains:<domain> | Adopt published domain types only after checking semantic equality; no second domain copy. |
| HTTP/REST, CLI, GUI | uim-framework:service, vibe.d; vibe-desktop for desktop integration | Preserve public routes, response codes, CLI commands and GUI configurations. |
| OData v4 | existing uim.service.presentation.odata; separately evaluate vibe-odata | Reuse current engine before migrating protocol ownership; verify metadata, query, CRUD and batch compatibility. |
| Document ports/storage | uim.service.ports.storages.documents and application.services.documents | Test document IDs, tenant isolation, read/write and persistence. Business document entities remain in the domain. |
| Token validation and request context | existing uim.service.infrastructure.security; eventual neko-security-foundation | Keep verifier and enforcement semantics; reject tampered, expired, wrong-tenant or unverified tokens; no trust shortcuts. The security foundation is not yet a replacement implementation. |
| Events/integration | existing Framework events; neko-integration-foundation dispatch interfaces | No duplicated event transport; verify idempotence, per-tenant isolation and offline behavior before adoption. |
| Platform provisioning and deployment policy | neko-platform | Keep deployment/orchestration separate from generic runtime and domain modules. |

## Phase 1

- Correct local base paths in Portal, Management, Authorization, examples and backlog. Management backend imports neko.service and needs the local dependency until migrated.
- The independent Portal backend's 72 source and 2 test D files were audited: they reference no UIM or neko.service namespaces or dyaml. Restore its direct vibe.d-only dependency set, preserving code, security rules and tests.
- Verify all tracked SDL manifests with a static guard and regression tests. Validate root/legacy Portal package resolution independently of legacy source compilation; describe, build and test standalone Portal with LDC.
- Portal design-time remains a separate unresolved namespace migration (its source imports neko.services.service, while the restored library declares neko.service). Do not advertise a successful design-time build based on describe.
- Next: migrate a consumer directly to uim-framework:service (module uim.service), using small import changes and actual build/test verification; audit the remaining 270 file contents and Framework's 10 additional modules before retiring the duplicate.
- No changes to unrelated offline PR #1. No blanket removal of local shared service dependencies, no security boundary changes or removal of tests.

## Phase 2 — design-time Portal (in progress)

- Direct dependency on released `uim-framework:service` and umbrella import `uim.service`. Keep the broader dependencies for now; standalone Portal and the other local service consumers remain unchanged.
- Replace obsolete `IdTemplate` mixin with Foundation `StringId` aliases using distinct Portal tags. Preserve text representations and explicit unassigned state; optional references must be checked before accessing their value.
- Add a separate, mandatory design-time LDC describe/build/test job. The existing independent backend job remains unchanged. This branch is not ready to merge until both jobs succeed.
- Source review of all 77 design-time D modules found further pre-existing incompatibilities: update DTOs omit tenant IDs referenced by use cases; controllers mix raw strings and typed IDs, and site lifecycle handlers lack a verified precheck in their scope. Treat these as separate fixes with tenant isolation tests, not as reasons to bypass checks. Do not deploy the design-time application until these issues have been resolved and verified.

### Phase 2a — tile vertical slice

The first LDC run (52110997909) resolved the direct Framework service dependency and passed all standalone tests, but failed both design-time compile steps on orphaned catch blocks in the tile controller. Align the controller with Framework JSON handlers and preserve route/status contracts; require an explicit tenant selector with no default fallback. Tile repository/port/use case lookup, update, delete, catalog filtering and search all carry TenantId. Added same-ID/different-tenant regression coverage, leading-zero identifiers, search and pagination, role validation and role preservation when an update omits roles. The header is a tenant selector, not proof of identity; do not deploy without verified authentication/authorization. Reuse Framework enum-name parsing and materialize array results; retain existing enumeration assertions and accept both static tile spellings. Remove the redundant discouraged ignoreDeprecations flag; existing buildRequirements handles the deprecation level.

### Phase 2b — section and menu item vertical slices

Replace self-inheriting SectionRepository and MenuItemRepository (flat maps) with the Framework tenant repository and domain ports. Align PageRepository and its port to tenant-scoped lookups, as sections require a verified parent page. Update both use cases, HTTP adapters and DTOs together, including persistence of the menu item's site ID, parent/target validation, cycle detection and protection against orphaning menu children. Delete operations derive the parent from the stored entity, and reject mismatched optional parent IDs. Missing role arrays on menu updates preserve existing restrictions. Tests exercise same IDs in two tenants, foreign page/site rejection and parent/child consistency. Explicit tenant selection is not authentication; deployment remains blocked pending verified identity and authorization. The current storage is in-memory; transactional cross-repository persistence remains a follow-up before production. Existing standalone CI and full design-time gates remain unchanged.
