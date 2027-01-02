# Legacy REST v1 contracts

For the Systems, Modeller and Portals applications, see the [legacy server declarations](../legacy-servers/README.md).

[Source snapshot](https://github.com/UIMSolutions/uim-rest-api/tree/292a124179071ea48913c9ec3407ad5a903e47b3/source/uim/rest/api) · [Interfaces](interfaces.csv) · [Operation declarations](operations.csv)

The 2019 library describes interfaces for vibe.d 0.8.5. This inventory is a migration aid. It registers no routes and makes no claim of wire compatibility.

## Reading the inventory

* Each of the 32 interfaces has a source file relative to the snapshot and a literal base path. Preserve trailing slashes during review.
* For the 27 nonempty mixin arguments, combine the 31 shared `EntityAPI` declarations in [package.d](https://github.com/UIMSolutions/uim-rest-api/tree/292a124179071ea48913c9ec3407ad5a903e47b3/source/uim/rest/api/package.d) with the interface-specific rows. The other five interfaces use only their own rows. There are 22 interface-specific declarations in total.
* Line numbers refer to the original declaration, including overloads. Blank method or path cells mean no explicit annotation. Commented examples are excluded. The version and event structures in the root module have no independent route.
* The candidate column suggests where to review behavior. It does not assert a replacement endpoint.

## Ownership review

| Candidate | Review scope |
| --- | --- |
| [directory](../../directory/README.md) | Users and groups. Establish whether legacy clients are tenants, applications or directory entries. |
| [authentication](../../authentication/README.md) | Accounts, login, password checks and sessions. Use the current identity flows. Do not copy historical credentials or sessions. |
| [authorization](../../authorization/README.md) | Map role and right semantics to policies with explicit tenant and resource boundaries. |
| [documents](../../documents/README.md) | Validate document and folder history, permissions and lock semantics. |
| [objects](../../objects/README.md) | Check binary content ownership and version identity separately from document metadata. |
| [logging](../../logging/README.md) | Review the server log input against the current ingestion contract. |
| businesspartner, finance, product, sales | Review business semantics in [uim-domains](https://github.com/UIMSolutions/uim-domains/tree/main/packages). REST adapters belong in the consuming applications. |
| review | No destination confirmed for these 13 resources. Keep their source references until a service owner accepts them. |

## Before migrating a consumer

1. Identify the actual client, payload shape, version IDs and status codes. Confirm inferred methods against client fixtures. The two count declarations share a GET path and one takes a body. Do not infer the overload from the URL alone.
2. Check each operation separately. In particular, the source assigns DELETE to `undeleteAllVersions`. Require explicit behavior tests before enabling any restore, cleanup or deletion. Keep unsupported operations disabled.
3. Exercise an isolated test tenant with synthetic records. Check tenant separation, expired sessions, denied actions, concurrent locks, version conflicts and restore behavior. Verify both responses and resulting state.
4. Retain the old client configuration for rollback until the new contract has been verified. No deployed consumers or records were changed by this inventory.

The historical DUB manifest says proprietary while LICENSE contains Apache-2.0. Clarify terms before copying implementation code. The archived source retains both files.
