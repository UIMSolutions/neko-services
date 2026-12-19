# Offline browser assets

The Diet web interfaces for `database` and `directory` ship pinned Tabler Core, HTMX and Tabler Icons, including the WOFF2 font and original licenses. They use same-origin URLs and require no CDN, npm install or external internet connection at runtime. Separate OpenUI5/Fiori applications and DUB's build-time dependency downloads are not covered by this guarantee.

## Verification

```sh
python3 scripts/check-offline-web-assets.py
python3 scripts/smoke-offline-web-assets.py database --build
```
Replace the example project name with the service to test. The second command requires DUB, LDC and the app's normal system development libraries. It compiles the service, starts a loopback-only process in a temporary directory, verifies the exact asset bytes and HTTP MIME types, and checks the rendered login page. It uses test-only configuration and no real credentials. It does not replace full end-to-end testing of application features.

Database server routes `/vendor/<file>` use embedded assets in the application configuration. The security gate allows only the eight known files without authentication so the login UI can load; unknown vendor paths and data routes are not opened. Directory routes use `/ui/assets` (or its configured UI base). The existing database desktop client remains unchanged.
