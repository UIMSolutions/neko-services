# Legacy server declarations

[Declaration catalog](routes.csv) · [REST interface inventory](../legacy-rest-api/README.md)

These are source declarations, not deployed endpoints. The three snapshots share a bootstrap and external database assumptions. Keep the existing Portal as the review target for web flows. Do not start a second listener or import the historical database.

| Source | Scope | Disposition |
| --- | --- | --- |
| [server-systems](https://github.com/UIMSolutions/server-systems/tree/faed37e5d3800a324f8e5eea5567bdf176274eb3/source/app.d) | 14 resource families and 10 explicit handlers | Compare users, roles, rights and sites with Portal. Review identity lifecycles in Directory, Authentication and Authorization. The semantics of system requests are unresolved. |
| [server-modeller](https://github.com/UIMSolutions/server-modeller/tree/580705e50f9b5060622433933f33e130319bd1a6/source/app.d) | 14 resource families and 13 explicit handlers | Keep modelling separate from identity administration. Review model metadata in uim-developer. Before implementing attribute add/remove, test duplicate adds, missing references, authorization and conflicting edits. No replacement is confirmed. |
| [server-portals](https://github.com/UIMSolutions/server-portals/tree/b7602e3436b8b99bcb15ea49c6afe5b65ca470ed/source/servers/portals/package.d#L54) | One GET pattern derived from registered class names | No fixed entity list. Require a reviewed, explicit resource list per tenant before exposing anything. The example POST/PUT registrations and static app routes are commented out. |

Line numbers refer to the linked files. A family preserves the AddRoutes prefix, controller stem and ActionCalls entity. Its expanded verbs depend on external mixins. The catalog excludes default router mixins, commented API examples, HTTP logs, local data and historical sessions. Portal and Modeller list UIM in DUB despite Apache license files. Check terms before reusing implementation code.

## Using the catalog

Group by source and kind as well as path. The same nine explicit routes occur in Systems and Modeller. The review column suggests an owner. A candidate identifies a current Portal read or page for comparison only. An empty value means no mapping was selected. In particular, do not forward login actions, convert GET logout to POST, or infer write access from list access.

Check the catalog offline from the repository root with `python3 tools/legacy_servers.py` and `python3 -m unittest discover -s tools`. Validation checks source text for candidate declarations. It cannot verify authentication, tenant isolation or response compatibility. Compare these with synthetic authorized and denied requests before migrating consumers.

To reproduce, place the three pinned checkouts under a common directory using their repository names. The extractor reads the specific D source layout at those revisions and does not execute it.

```sh
python3 tools/legacy_servers.py --extract /path/to/checkouts > /tmp/server-routes.csv
diff -u docs/legacy-servers/routes.csv /tmp/server-routes.csv
```
