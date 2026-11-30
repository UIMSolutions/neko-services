# Approuter — NEKO Document Management

Single entry point on SAP BTP Cloud Foundry:

* serves the Fiori app (`resources/` = copy of `../frontend`, created by the MTA build or `npm run start:local`),
* authenticates users against XSUAA and forwards their JWT to the backend (`forwardAuthToken`),
* protects modifying requests with a CSRF token (`X-CSRF-Token: Fetch`, handled by `frontend/model/session.js`),
* leaves `/api/v1/health` and the token-protected share links `/api/v1/public/shares/*` unauthenticated.

The backend verifies the forwarded XSUAA token (RS256, `verificationkey` of the bound XSUAA
instance) and maps `$XSAPPNAME.Read|Write|Admin` to its own scopes.

## Local run

```bash
# fill in the credentials of: cf create-service-key documents-xsuaa local
npm install
npm run start:local                         # http://localhost:5000, backend expected on :8094
```

`default-env.json` contains secrets once filled in. It is listed in `../.gitignore` and must never be deployed.

## Files

| File | Purpose |
| --- | --- |
| `xs-app.json` | Routes: health and share links (public), `/api/v1/*` and `/odata/v4/documents/*` → `documents-srv`, everything else → `resources/` |
| `xs-security.json` | Scopes `Read`, `Write`, `Admin`; role templates Viewer / Editor / Administrator |
| `default-env.json` | Local only: simulated `VCAP_SERVICES` and the `documents-srv` destination |
