# Custom Domain

Serve applications under your own domain names. Custom Domain manages domains, key pairs, certificates, TLS
configurations, route mappings, trusted (client CA) certificates and DNS records. It is modelled on SAP Custom Domain
Service.

## Programs

One code base, one build configuration per program (`dub build --config=…`, results in `build/`):

| Configuration | Program | What it is |
|---|---|---|
| `server` | `neko-custom-domain-server` | the whole web application: console, REST, OData v4, login, tenants, roles |
| `service` | `neko-custom-domain-service` | the same API and health checks without the web console |
| `desktop` | `neko-custom-domain-desktop` | a window (WebKitGTK) for the current user, without login; no API for other programs |
| `cli` | `neko-custom-domain-cli` | command line client of a running server or service; contains no storage and no business logic |
| `library` | – | for other D programs: use cases, storages, the whole service, or only the typed client |
| `test` | – | unit, integration (HTTP, HTTPS) and architecture tests: `dub test --config=test` |

`server` and `service` run on Linux, Podman, Docker, Kubernetes and SAP BTP Cloud Foundry, `desktop` also as a Flatpak.

The web console uses tabler.io and htmx, both served by the program itself. It has a collapsible navigation on the
left (Alt+[) and a collapsible panel with profile, notifications, quick settings, help and program information on the
right (Alt+]). Version, mode and architecture are in the help menu under *About this program*.
It speaks the languages of the NATO members and Japanese, 30 in all; choose one in the user menu.

## Quick start: server

Needs a D compiler with dub, and the libraries of the storages (Debian, Ubuntu: `libpq-dev libsqlite3-dev libssl-dev`).

```bash
dub build --config=server
CUSTOM_DOMAIN_ADMIN_PASSWORD='choose a password' ./build/neko-custom-domain-server
```

Open <http://localhost:8101/> and log in as `admin`. Without `CUSTOM_DOMAIN_ADMIN_PASSWORD` a password is generated
and logged once, on the first start. The overview of an empty tenant offers to create demo data.

## Quick start: desktop

```bash
scripts/install-flatpak.sh                          # Flatpak; needs flatpak-builder and the Flathub remote
flatpak run io.github.UIMSolutions.CustomDomain
```

Without Flatpak, with `libwebkit2gtk-4.1-dev` and `libgtk-3-dev`:

```bash
dub build --config=desktop && ./build/neko-custom-domain-desktop
```

Data is in `$XDG_DATA_HOME/uim-custom-domain`, optional settings in `$XDG_CONFIG_HOME/uim-custom-domain/default.json`.
Exports and backups are saved in the download folder. The Flatpak has no network access, so
it cannot check DNS records.

## Command line client

```bash
dub build --config=cli
neko-custom-domain-cli login admin --url=https://domains.example.com    # asks for the password
neko-custom-domain-cli list domains --filter="status eq 'active'"
neko-custom-domain-cli create domains domainName=shop.example.com
neko-custom-domain-cli create keys subject="CN=shop.example.com" domains=shop.example.com managed=true
neko-custom-domain-cli create certificates keyId=ID certificatePem=@chain.pem
neko-custom-domain-cli renew ID                                         # a certificate
neko-custom-domain-cli check-dns ID                                     # exit code 1 if it differs
neko-custom-domain-cli export domains.yaml domains
neko-custom-domain-cli health ready                                     # exit code 1 if it is down
neko-custom-domain-cli --help                                           # all commands
```

The session is kept in `$XDG_CONFIG_HOME/uim-custom-domain/session.json`, readable for you only. In pipelines set
`CUSTOM_DOMAIN_URL` and `CUSTOM_DOMAIN_TOKEN` instead. Certificates of HTTPS servers are verified; name an own
authority with `--ca-file`.

## Use in another D program

```sdl
dependency "custom-domain" path="../custom-domain"
subConfiguration "custom-domain" "library"
```

[examples/embedded](examples/embedded/source/app.d) calls the use cases directly, runs the service inside of the
process and talks to it with the typed client. Without a configuration file the storage is `memory`.

```d
auto client = new CustomDomainClient("https://domains.example.com");
client.login("admin", password);
foreach (d; client.api.domains.list("status eq 'active'").items)
  writeln(d.domainName);
```

## What the service does, and what it does not

| It does | It does not |
|---|---|
| Generate key pairs and signing requests (CSR), and keep the private keys encrypted; or register the CSR of a key pair of your own | Accept private keys, or show them in the console or any API |
| Check uploaded chains: order, signatures, the key pair, and that the names (SAN) cover the domains | Issue certificates, or check that browsers trust the authority |
| Compare DNS records with the DNS | Change the DNS |
| Keep the configuration of domains, TLS and routes, and write the certificate files for a proxy | Terminate TLS or route traffic itself |

## Certificate workflow

1. Create the **domain**.
2. Create the **key pair**. With *Generate the key pair here* (`managed`) the service makes it and its CSR; this needs
   `CUSTOM_DOMAIN_KEY_SECRET`. Or register the CSR of a key pair made with your own tool, e.g. openssl.
3. Have your certification authority sign the CSR.
4. Create the **certificate**, upload the signed chain (server certificate first, then the intermediate ones) and
   activate it on one or more domains. This replaces the certificate those domains had before.
5. Map a **route** of the domain to the standard route of the application.
6. Create the **DNS record** in your DNS and here, and let the service **check** it.

A notification warns 30 days before a certificate expires (`CUSTOM_DOMAIN_EXPIRY_WARNING_DAYS`). **Renew** then creates
a successor with a new key pair for the same names: sign its CSR, upload the chain and activate it. Until then the
former certificate stays in use. Key pairs of your own are renewed by registering a new one.

For the domain `example.com` a certificate for `*.example.com` is accepted too, as applications have host names below
the domain. A certificate without subject alternative names covers nothing, as browsers ignore the common name.

### Certificates for the TLS server

The service does not terminate TLS. On its computer, with its settings, this writes the files for a proxy:

```bash
neko-custom-domain-server tls-files /etc/proxy/certs [TENANT]   # shop.example.com.crt, .key and .ca.crt
```

They cover the active domains with a certificate; `.ca.crt` holds the trusted certificates if client authentication is
on. `*.example.com` is written as `_wildcard.example.com`. Run it again and reload the proxy after a change; files of
domains that are no longer active are not deleted. Each private key written is recorded in the audit log.

### The secret of the private keys

Set `CUSTOM_DOMAIN_KEY_SECRET` to at least 32 random characters (`openssl rand -hex 32`) and keep a copy apart from the
backups. Private keys are encrypted with it (AES-256-GCM), also in backups. Without it they cannot be recovered, and it
cannot be changed afterwards. With the storage `memory` a random one is used.

## Users, roles and tenants

| Role | Scopes | May |
|---|---|---|
| Viewer | Read | see everything in the tenant |
| DomainManager | Read, Write | maintain domains, keys, certificates, TLS, routes and DNS records |
| Administrator | Read, Write, Admin | also users, roles, audit log and, in the provider tenant, tenants |

Administrators create further roles. Admin does not include Write. Passwords are stored as PBKDF2 hashes; an account
is locked for 15 minutes after 5 failed sign-ins.

The tenant `default` is the **provider tenant**. Its administrators onboard, suspend and offboard the other tenants.
Data, settings, sessions, exports and backups are isolated by tenant, and the tenant always comes from the token. A domain name can be registered by one
tenant only.

| Plan | Domains | Certificates | Users |
|---|---|---|---|
| free | 3 | 5 | 5 |
| standard | 100 | 200 | 100 |
| enterprise | unlimited | unlimited | unlimited |

Each tenant has its own settings: default language of new users, days of warning before expiry, and retention of the
audit log. What is not set follows the configuration of the service.

A backup of the whole service and its restoration are for administrators of the provider tenant.

## Backup, restore, export, import

| | Content | Format | Use |
|---|---|---|---|
| Backup, restore | everything of a tenant or of the service, with users, roles and password hashes | JSON with a checksum | replaces the data; also moves it to another storage |
| Export, import | domains, certificates, routes, DNS records … without users and roles | JSON or YAML, CSV for one resource | other programs, other tenants; each entry is validated |

In the console: *Backup and data*. With REST: see below. With a running service: `neko-custom-domain-cli backup`,
`restore`, `export`, `import`. Without one, directly on the storage, with the program of the server:

```bash
neko-custom-domain-server help
neko-custom-domain-server backup backup.json
neko-custom-domain-server import domains.csv domains --tenant=acme
neko-custom-domain-server reset-password admin
```

With the storage `file`, stop the server first.

To change the storage, write a backup, set `CUSTOM_DOMAIN_STORAGE` and restore the backup.

## API

REST: `/api/v1/custom-domain`, OData v4: `/odata/v4/custom-domain` (`$metadata`, `$filter`, `$orderby`, `$search`, …).
Sign in with `POST /auth/login` and send the token as `Authorization: Bearer …`.

```bash
TOKEN=$(curl -s localhost:8101/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"…","tenant":"default"}' | jq -r .access_token)
curl -s localhost:8101/api/v1/custom-domain/domains -H "Authorization: Bearer $TOKEN"
```

| Path below `/api/v1/custom-domain` | Methods |
|---|---|
| `/domains`, `/keys`, `/certificates`, `/tls-configurations`, `/mappings`, `/trusted-certificates`, `/dns-records` | GET, POST; with `/{id}`: GET, PUT, PATCH, DELETE |
| `/domains/{id}/activate`, `/domains/{id}/deactivate` | POST |
| `/certificates/{id}/upload-chain`, `/activate` (`{"domains": […]}`), `/deactivate` | POST |
| `/certificates/{id}/renew` (answers the successor) | POST |
| `/dns-records/{id}/check` | POST |
| `/tenants`, `/users`, `/roles`, `/logs` (Admin) | as above; logs are read only |
| `/users/{id}/unlock`, `/logs/purge` (Admin) | POST |
| `/export?resource=&format=json\|yaml\|csv` | GET |
| `/import?resource=&format=json\|yaml\|csv&overwrite=true` | POST |
| `/backup` (`?scope=service`: all tenants), `/restore` (Admin) | GET, POST |
| `/settings` of the tenant (changes: Admin) | GET, PATCH |
| `/statistics`, `/dashboard`, `/notifications`, `/search?q=` | GET |

Outside that path: `/auth/login`, `/auth/me`, `/auth/password`, `/auth/logout`, `/auth/config` and the health checks.

| Health check | Answer |
|---|---|
| `/health` | state of service and storage; 503 if the storage does not answer |
| `/health/live` | 200 as long as the process answers: restart it otherwise |
| `/health/ready` | 200 if requests can be answered; 503 without storage and while the service is stopping |

The typed interface for D programs is in
[presentation/rest](source/uim/platform/custom_domain/presentation/rest/api.d) (`vibe.web.rest`).

Lists return `{"items": […], "totalCount": n}`, errors `{"error": {"code", "message"}}` in the language of
`Accept-Language`.

## Configuration

Order: [config/default.json](config/default.json), then `CUSTOM_DOMAIN_*` environment variables, then `PORT` and
`VCAP_SERVICES` of Cloud Foundry. Every key of the file has a variable: `expiryWarningDays` is
`CUSTOM_DOMAIN_EXPIRY_WARNING_DAYS`. Secrets are accepted only from the environment. A wrong value stops the start
with a message that names the variable.

| Variable | Default | Meaning |
|---|---|---|
| `CUSTOM_DOMAIN_HOST`, `CUSTOM_DOMAIN_PORT` | `127.0.0.1`, `8101` | address; the container image listens on all interfaces |
| `CUSTOM_DOMAIN_STORAGE` | `file`, without the file `memory` | `memory`, `file`, `sqlite`, `postgres` or `mongodb` |
| `CUSTOM_DOMAIN_DATA_FILE`, `CUSTOM_DOMAIN_SQLITE_FILE` | `data/custom-domain.json`, `.db` | files of these storages |
| `CUSTOM_DOMAIN_POSTGRES_URL` | bound service | secret; `postgresql://user:password@host:5432/database` |
| `CUSTOM_DOMAIN_MONGO_URI`, `CUSTOM_DOMAIN_MONGO_DATABASE` | bound service, `custom_domain` | the URI is a secret |
| `CUSTOM_DOMAIN_AUTH_MODE` | `jwt` | `jwt` (built-in login) or `open` (no login, development only); an XSUAA binding wins |
| `CUSTOM_DOMAIN_JWT_SECRET` | random | secret, at least 32 characters; without it sessions end with the process |
| `CUSTOM_DOMAIN_KEY_SECRET` | – | secret, at least 32 characters; needed to generate key pairs, see above |
| `CUSTOM_DOMAIN_DNS_SERVER` | of the system | IP address, with `:port` if it is not 53, of the DNS server that is asked |
| `CUSTOM_DOMAIN_ADMIN_PASSWORD` | generated | secret; first password of `admin` |
| `CUSTOM_DOMAIN_DEFAULT_LANGUAGE` | `en` | language when the browser asks for none of the 30 |
| `CUSTOM_DOMAIN_TLS_CERT_FILE`, `CUSTOM_DOMAIN_TLS_KEY_FILE` | – | certificate chain and private key (PEM) for HTTPS |
| `CUSTOM_DOMAIN_HTTPS_ENABLED` | on with these files | `true` or `false` |
| `CUSTOM_DOMAIN_HTTP_ENABLED` | on without HTTPS | `true` or `false`; at least one of the two must be on |
| `CUSTOM_DOMAIN_HTTPS_PORT` | `8443` | port of HTTPS if both are on; one alone uses `CUSTOM_DOMAIN_PORT` |
| `CUSTOM_DOMAIN_SHUTDOWN_DELAY_SECONDS` | `0` | after SIGTERM: still answer, but report "not ready" |
| `CUSTOM_DOMAIN_SHUTDOWN_GRACE_SECONDS` | `8` | then take no new connections and finish running requests for so long |
| `CUSTOM_DOMAIN_DESKTOP_STORAGE` | `sqlite` | desktop mode: `sqlite`, `file` or `memory` |

## Deployment

Use HTTPS for everyone outside your own computer: set the two TLS variables, or put a proxy in front.
The two files switch HTTPS on and HTTP off. `CUSTOM_DOMAIN_HTTP_ENABLED=true` keeps HTTP as well, without a redirect:
passwords sent there are readable on the way. Changes apply after a restart.

### Podman and Docker

```bash
podman build -t uim-platform/custom-domain .        # or: docker build …
podman run -p 127.0.0.1:8101:8101 -v custom-domain-data:/data \
  -e CUSTOM_DOMAIN_JWT_SECRET="$(openssl rand -hex 32)" -e CUSTOM_DOMAIN_ADMIN_PASSWORD='choose a password' \
  uim-platform/custom-domain
```

Only the API: `podman build --build-arg PROGRAM=service -t uim-platform/custom-domain-service .`

With PostgreSQL: copy [.env.example](.env.example) to `.env`, fill it in and run `docker compose up -d --build`.

### Kubernetes

Push the image to your registry and enter it in [k8s/deployment.yaml](k8s/deployment.yaml). Copy
[k8s/secret.example.yaml](k8s/secret.example.yaml) to `k8s/secret.yaml` and fill it in.

```bash
for f in configmap secret deployment service; do kubectl apply -f k8s/$f.yaml; done
```

For PostgreSQL set `CUSTOM_DOMAIN_STORAGE: "postgres"` in the ConfigMap and `postgresUrl` in the Secret. The volume
for `/data` is then not needed. Keep one replica.

The liveness probe asks `/health/live`, so a failed database does not restart the pod; the readiness probe asks
`/health/ready`. When a pod ends, it reports "not ready" for 5 seconds before it stops taking requests.

### SAP BTP, Cloud Foundry

[manifest.yml](manifest.yml) deploys the image and the approuter, and names the two services to create first (XSUAA and
PostgreSQL). Users and roles then come from the role collections in
[approuter/xs-security.json](approuter/xs-security.json). The tenant comes from the token; onboarding other
subaccounts through the SaaS registry is not set up.

## Development

```bash
dub test --config=test        # memory, file and sqlite
scripts/test-storages.sh      # also PostgreSQL and MongoDB, if they are installed
scripts/fetch-vendor.sh       # renews tabler.io, htmx and the icons in public/vendor (needs npm)
scripts/flatpak-sources.py    # after a change of dub.selections.json
```

The texts of the program are in `resources/messages/<language>.properties`; a test checks that every language has all
of them.

```
source/      domain → ports → application → persistence, infrastructure → presentation;
             composition connects them, app.d is the entry point of the programs
views/       Diet templates         public/     styles, script, tabler.io, htmx
resources/   texts in 30 languages  config/     default settings
tests/       use cases, HTTP with the typed client, and the rules of the layers
examples/    the library in another program
approuter/, k8s/, packaging/flatpak/, compose.yaml, manifest.yml, Containerfile, Dockerfile   deployment
```

More: [docs/naf.md](docs/naf.md) (architecture description, NAF v4), [docs/uml.md](docs/uml.md) (diagrams).

## License

Apache 2.0, see [LICENSE](../LICENSE).
