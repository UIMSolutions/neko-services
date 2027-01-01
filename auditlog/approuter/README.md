# Approuter

Single entry point on SAP BTP, Cloud Foundry: XSUAA login, CSRF protection for `/api/v1/*` and
`/odata/v4/auditlog/*`, and routing of everything to the server (destination `auditlog-srv`).
The server has its own web pages, so the approuter serves no files. Roles are checked by the
server: `AuditViewer` reads, `AuditAdmin` manages, `AuditWriter` writes records.

Local run (server on port 8085 with `AL_JWT_PUBLIC_KEY` and `AL_JWT_AUDIENCE` of the service key):

```sh
cf create-service-key auditlog-xsuaa local && cf service-key auditlog-xsuaa local
# copy the credentials into default-env.json (never commit it)
npm install
npm start   # http://localhost:5000
```
