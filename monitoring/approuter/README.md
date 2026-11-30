# Approuter — NEKO Cloud Monitoring

Single entry point on SAP BTP Cloud Foundry:

* serves the Fiori app (`resources/` = copy of `../frontend`, created by the MTA build or `npm run start:local`),
* authenticates users against XSUAA and forwards their JWT to the backend (`forwardAuthToken`),
* protects modifying requests with a CSRF token (`X-CSRF-Token: Fetch` — handled by `frontend/model/session.js`).

The backend verifies the forwarded XSUAA token (RS256, `verificationkey` of the bound
XSUAA instance) and maps the scopes `$XSAPPNAME.Read|Ingest|Write|Admin` to its own scopes.
Agents that push metrics use the client-credentials grant of the XSUAA instance
(`authorities: $XSAPPNAME.Ingest`) or a local `agent` user (`POST /api/v1/auth/token`).

## Local run

```bash
# fill in the credentials of: cf create-service-key monitoring-xsuaa local
npm install
npm run start:local                         # http://localhost:5000, backend expected on :8093
```

`default-env.json` contains secrets once filled in — it is listed in `../.gitignore` and must never be deployed.

## Files

| File | Purpose |
|---|---|
| `xs-app.json` | Routes: `/api/v1/health` (public), `/api/v1/*` and `/odata/v4/monitoring/*` → `monitoring-srv`, everything else → `resources/` |
| `xs-security.json` | Scopes `Read`, `Ingest`, `Write`, `Admin`; role templates Viewer / Agent / Operator / Administrator |
| `default-env.json` | Local only: simulated `VCAP_SERVICES` and the `monitoring-srv` destination |
