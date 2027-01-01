# hdb approuter

Optional single entry point on SAP BTP, Cloud Foundry (`mta.yaml`). XSUAA protects the web console (`/admin`); `/api/v1`
and `/odata/v4` pass through without XSUAA, because the database authenticates every request with its own users, roles and
Bearer tokens. Without an approuter, `manifest.yml` deploys the server alone with the same login.

`csrfProtection` is off for `/admin`: the server itself refuses changes that come from another site.

Local: `npm install`, fill `default-env.json` (never committed), start the server on port 8080, then `npm start` and open
http://localhost:5000.
