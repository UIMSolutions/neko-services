# Translation Hub

Translate software texts and documents, and manage the translation of applications: projects with their texts, a
company glossary, own translation repositories (company MLTR), files and background jobs. It is modelled on SAP
Translation Hub and answers the requests of its APIs for software and document translation.

## Programs

One code base, one build configuration per program (`dub build --config=…`, results in `build/`):

| Configuration | Program | What it is |
|---|---|---|
| `server` | `neko-translation-server` | the whole web application: console, REST, OData v4, login, tenants, roles |
| `service` | `neko-translation-service` | the same API and health checks without the web console |
| `desktop` | `neko-translation-desktop` | a window (WebKitGTK) for the current user, without login; no API for other programs |
| `cli` | `neko-translation-cli` | command line client of a running server or service; contains no storage and no business logic |
| `library` | – | for other D programs: use cases, storages, the whole service, or only the typed client |
| `test` | – | unit, integration (HTTP, HTTPS) and architecture tests: `dub test --config=test` |

`server` and `service` run on Linux, Podman, Docker, Kubernetes and SAP BTP Cloud Foundry, `desktop` also as a Flatpak.

> **The translation engine is simulated.** The four providers (`mltr`, `machineMt`, `companyMltr`, `llm`) use a small
> built-in dictionary from English to German, French, Spanish and Italian. Any other text comes back marked with the
> target language, for example `[ja] Save`. To connect a real engine, implement `ITranslationProviderGateway` in
> `infrastructure/clients/`.

The web console uses tabler.io and htmx, both served by the program itself. It has a collapsible navigation on the
left (Alt+[) and a collapsible panel with profile, notifications, quick settings, help and program information on the
right (Alt+]). Version, mode and architecture are in the help menu under *About this program*.
It speaks the languages of the NATO members and Japanese, 30 in all; choose one in the user menu. Projects can be
translated between more languages than these.

## Quick start: server

Needs a D compiler with dub, and the libraries of the storages (Debian, Ubuntu: `libpq-dev libsqlite3-dev libssl-dev`).

```bash
dub build --config=server
TRANSLATION_ADMIN_PASSWORD='choose a password' ./build/neko-translation-server
```

Open <http://localhost:8096/> and log in as `admin`. Without `TRANSLATION_ADMIN_PASSWORD` a password is generated
and logged once, on the first start. The overview of an empty tenant offers to create demo data.

## Quick start: desktop

```bash
scripts/install-flatpak.sh                          # Flatpak; needs flatpak-builder and the Flathub remote
flatpak run io.github.UIMSolutions.Translation
```

Without Flatpak, with `libwebkit2gtk-4.1-dev` and `libgtk-3-dev`:

```bash
dub build --config=desktop && ./build/neko-translation-desktop
```

Data is in `$XDG_DATA_HOME/uim-translation`, optional settings in `$XDG_CONFIG_HOME/uim-translation/default.json`.
Exports and backups are saved in the download folder. The Flatpak has no network access.

## Command line client

```bash
dub build --config=cli
PATH=$PWD/build:$PATH
neko-translation-cli login admin --url=https://translation.example.com     # asks for the password
neko-translation-cli translate "Save" "Cancel" --from=en --to=de
neko-translation-cli create projects name=Webshop targetLanguages=de,fr
neko-translation-cli import-texts Webshop i18n.properties
neko-translation-cli translate-project Webshop
neko-translation-cli export-texts Webshop de --out=i18n_de.properties
neko-translation-cli list texts --filter="status eq 'translated'"
neko-translation-cli health ready                                          # exit code 1 if it is down
neko-translation-cli --help                                                # all commands
```

The session is kept in `$XDG_CONFIG_HOME/uim-translation/session.json`, readable for you only. In pipelines set
`TRANSLATION_URL` and `TRANSLATION_TOKEN` instead. Certificates of HTTPS servers are verified; name an own
authority with `--ca-file`.

## Use in another D program

```sdl
dependency "translation" path="../translation"
subConfiguration "translation" "library"
```

[examples/embedded](examples/embedded/source/app.d) calls the use cases directly, runs the service inside of the
process and talks to it with the typed client. Without a configuration file the storage is `memory`.

```d
auto client = new TranslationClient("https://translation.example.com");
client.login("admin", password);
foreach (t; client.api.translate(TextsBody("en", "de", ["Save"])).translations)
  writeln(t.translatedText);
```

## Translating


1. Create a **project** with its source and target languages.
2. Add **texts**, each with a key that is unique in the project, or import them (JSON, YAML, CSV, `.properties`).
3. Maintain the **glossary**. Mandatory terms apply to every provider, the others only to `companyMltr`.
4. Select a **company MLTR**, if you have one: its translations are used before any other provider.
5. **Translate** the project, or submit a **job** that does it in the background.
6. Correct and **confirm** translations. What a person saved or confirmed is not replaced by the machine.

Changing a source text discards its translations. Each translation has an estimated quality. Documents can be plain
text, Markdown, HTML, XLIFF 1.2, JSON (only the values), `.properties` (only the values) and, as base64, Word,
PowerPoint and Excel files (`.docx`, `.pptx`, `.xlsx` and their templates); their structure is kept. Without a source
language it is recognized from the text.
*Translate* in the console is for single texts, which are not stored.

### Company MLTR

A company MLTR (multilingual text repository) holds translations that your company already has. Create one, upload
XLIFF 1.2 files and **activate** it. The activation checks all files together: one source language, no entry without
an ID, text or translation, no ID twice in a language, and the same source text and type of an ID everywhere. After a
change of its files it has to be activated again. Its translations have the quality 99, or 1 if they had to be cut to
the maximum length of a text.

### Projects with files

A project of the type *File* reads its texts from files: `.properties`, JSON, XLIFF 1.2, Android `strings.xml` and iOS
`.strings`. Upload them in the console, translate, and download a ZIP archive with one file per language
(`i18n_de.properties`). Missing translations stay in the source language. When you upload a file again, unchanged texts
keep their translations. Text type and maximum length are read from comments such as `#XBUT,10: on a button`.

### Post-editing and review

*Review required*: a new translation is *in review* until somebody confirms it. *Post-editing required*: it is first
*in post-editing*; finish that to start the review, or send it back. A changed translation starts again.

## Users, roles and tenants

| Role | Scopes | May |
|---|---|---|
| Viewer | Read | see projects, texts, the glossary and jobs of the tenant |
| Translator | Read, Write | translate; maintain projects, texts, the glossary and jobs |
| Administrator | Read, Write, Admin | also users, roles, audit log and, in the provider tenant, tenants |

Administrators create further roles. Admin does not include Write. Passwords are stored as PBKDF2 hashes; an account
is locked for 15 minutes after 5 failed sign-ins.

The tenant `default` is the **provider tenant**. Its administrators onboard, suspend and offboard the other tenants.
Data, settings, sessions, exports and backups are isolated by tenant, and the tenant always comes from the token.

| Plan | Projects | Texts | Users |
|---|---|---|---|
| free | 3 | 500 | 5 |
| standard | 100 | 50,000 | 100 |
| enterprise | unlimited | unlimited | unlimited |

Each tenant has its own settings: default language of new users, default translation provider, and retention of the
audit log. What is not set follows the configuration of the service.

A backup of the whole service and its restoration are for administrators of the provider tenant.

## Backup, restore, export, import

| | Content | Format | Use |
|---|---|---|---|
| Backup, restore | everything of a tenant or of the service, with users, roles and password hashes | JSON with a checksum | replaces the data; also moves it to another storage |
| Export, import | projects, texts with translations, glossary; no users and roles | JSON or YAML, CSV for one resource | other programs, other tenants; each entry is validated |

In the CSV of the texts, each language has a column `translation:<language>`.

In the console: *Backup and data*. With REST: see below. With a running service: `neko-translation-cli backup`,
`restore`, `export`, `import`. Without one, directly on the storage, with the program of the server:

```bash
neko-translation-server help
neko-translation-server backup backup.json
neko-translation-server import texts.csv texts --tenant=acme
neko-translation-server reset-password admin
```

With the storage `file`, stop the server first.

To change the storage, write a backup, set `TRANSLATION_STORAGE` and restore the backup.

## API

REST: `/api/v1/translation`, OData v4: `/odata/v4/translation` (`$metadata`, `$filter`, `$orderby`, `$search`, …).
Sign in with `POST /auth/login` and send the token as `Authorization: Bearer …`.

```bash
TOKEN=$(curl -s localhost:8096/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"admin","password":"…","tenant":"default"}' | jq -r .access_token)
curl -s localhost:8096/api/v1/translation/translate -H "Authorization: Bearer $TOKEN" \
  -H 'Content-Type: application/json' -d '{"sourceLanguage":"en","targetLanguage":"de","texts":["Save"]}'
```

| Path below `/api/v1/translation` | Methods |
|---|---|
| `/projects`, `/texts`, `/glossaries`, `/company-mltrs` | GET, POST; with `/{id}`: GET, PUT, PATCH, DELETE |
| `/jobs` | GET, POST; with `/{id}`: GET, DELETE |
| `/projects/{id}/activate`, `/translate`, `/archive`, `/reopen` | POST |
| `/texts/{id}/translate`, `/set-translation`, `/review`, `/finish-post-editing`, `/send-back` | POST |
| `/company-mltrs/{id}/activate` | POST |
| `/company-mltrs/{id}/files?name=` (body: XLIFF, `application/x-xliff+xml`) | GET, POST; with `/{file}`: DELETE |
| `/jobs/{id}/process`, `/cancel`, `/retry`; `/process-jobs` | POST |
| `/translate`, `/documents/translate`, `/documents/translate/async` | POST |
| `/languages`, `/domains`, `/text-types`, `/providers`, `/resources` | GET |
| `/tenants`, `/users`, `/roles`, `/logs` (Admin) | GET, POST; with `/{id}`: GET, PUT, PATCH, DELETE; logs are read only |
| `/users/{id}/unlock`, `/logs/purge` (Admin) | POST |
| `/export?resource=&format=json\|yaml\|csv` | GET |
| `/import?resource=&format=json\|yaml\|csv&overwrite=true` | POST |
| `/backup` (`?scope=service`: all tenants), `/restore` (Admin) | GET, POST |
| `/settings` of the tenant (changes: Admin) | GET, PATCH |
| `/statistics`, `/notifications`, `/search?q=` | GET |

Outside that path: `/auth/login`, `/auth/me`, `/auth/password`, `/auth/logout`, `/auth/config` and the health checks.

| Health check | Answer |
|---|---|
| `/health` | state of service and storage; 503 if the storage does not answer |
| `/health/live` | 200 as long as the process answers: restart it otherwise |
| `/health/ready` | 200 if requests can be answered; 503 without storage and while the service is stopping |

The typed interface for D programs is in
[presentation/rest](source/uim/platform/translation/presentation/rest/api.d) (`vibe.web.rest`).

### APIs of SAP Translation Hub

Programs written for SAP Translation Hub need another base URL and a token of this service. Not in desktop mode.

| Path below `/translationhub/api/v2` | Methods |
|---|---|
| `/languages`, `/domains`, `/texttypes` | GET |
| `/translate` | POST; company MLTR, then verified translations, then machine translation; `minQuality`, `statsOnly`, `searchData` |
| `/fileProjects` | GET, POST; with `/{id}`: GET, PUT, DELETE |
| `/fileProjects/{id}/files` | GET, POST (multipart: `file`, `filePath`, `pathToGenerateTranslations`); with `/{file}`: DELETE |
| `/fileProjects/{id}[/files/{file}]/executions` | GET, POST `{"operation": "PULL_TRANSLATE"}`; with `/{execution}`: GET, DELETE (cancel) |
| `/fileProjects/{id}[/files/{file}]/translations?language=` | GET |
| `/fileProjects/{id}/files/content`, `/files/{file}/content` | GET, a ZIP archive |

| Path below `/document-translation/api/v1` | Methods |
|---|---|
| `/translation` | POST; a multipart `file`, the document itself, or JSON; at most 40,000 characters, fewer for ja, zh, ko, th |
| `/translation/jobs` | GET, POST; with `/{id}`: GET, DELETE; `/{id}/result`: GET |
| `/translation/jobs/storageconsumption`, `/languages` | GET |

```bash
curl -s "localhost:8096/document-translation/api/v1/translation?targetLanguage=de" \
  -H "Authorization: Bearer $TOKEN" -F file=@letter.docx -o letter_de.docx
```

Documents of these jobs belong to the user who sent them and are deleted after three days (600 MiB per user).

Different from SAP, or not there:

- The engine is simulated, see above. Quality figures are estimates of this service.
- Projects of Git repositories and ABAP systems can be described, but not connected: there is no `gitProjects` or
  `abapProjects`, and no operation that pushes translations.
- PDF files are not supported. Office texts are translated piece by piece as they are formatted: a sentence with a bold
  word in the middle is three pieces. `strictMode` is accepted without an effect.
- SAP does not document everything. Assumptions are the member `code` in `/languages`, the header `Source-Language` of
  translated files, and the HTTP status as error code where SAP has no own one.
- A backup contains company MLTRs and files, the export does not.

### Errors and lists

Lists return `{"items": […], "totalCount": n}`, errors `{"error": {"code", "message"}}` in the language of
`Accept-Language`. Invalid input is answered with 400, a duplicate or unsuitable state with 409, and a violated
business rule with 422.

## Configuration

Order: [config/default.json](config/default.json), then `TRANSLATION_*` environment variables, then `PORT` and
`VCAP_SERVICES` of Cloud Foundry. Every key of the file has a variable: `maxTextLength` is
`TRANSLATION_MAX_TEXT_LENGTH`. Secrets are accepted only from the environment. A wrong value stops the start with a
message that names the variable. `neko-translation-server config` shows the effective settings.

| Variable | Default | Meaning |
|---|---|---|
| `TRANSLATION_HOST`, `TRANSLATION_PORT` | `127.0.0.1`, `8096` | address; the container image listens on all interfaces |
| `TRANSLATION_HTTP_ENABLED` | on without HTTPS | `true` or `false`; on `TRANSLATION_PORT` |
| `TRANSLATION_HTTPS_ENABLED` | on with a certificate | `true` or `false`; needs the two TLS files |
| `TRANSLATION_HTTPS_PORT` | `8443`; without HTTP: `TRANSLATION_PORT` | port of HTTPS |
| `TRANSLATION_STORAGE` | `file`, without the file `memory` | `memory`, `file`, `sqlite`, `postgres` or `mongodb` |
| `TRANSLATION_DATA_FILE`, `TRANSLATION_SQLITE_FILE` | `data/translation.json`, `.db` | files of these storages |
| `TRANSLATION_POSTGRES_URL` | bound service | secret; `postgresql://user:password@host:5432/database` |
| `TRANSLATION_MONGO_URI`, `TRANSLATION_MONGO_DATABASE` | bound service, `translation` | the URI is a secret |
| `TRANSLATION_AUTH_MODE` | `jwt` | `jwt` (built-in login) or `open` (no login, development only); an XSUAA binding wins |
| `TRANSLATION_JWT_SECRET` | random | secret, at least 32 characters; without it sessions end with the process |
| `TRANSLATION_ADMIN_PASSWORD` | generated | secret; first password of `admin` |
| `TRANSLATION_DEFAULT_LANGUAGE` | `en` | language when the browser asks for none of the 30 |
| `TRANSLATION_PROVIDERS`, `TRANSLATION_DEFAULT_PROVIDER` | all four, `machineMt` | translation engines on offer |
| `TRANSLATION_JOB_INTERVAL_SECONDS` | `5` | how often pending jobs are processed; `0` = not at all |
| `TRANSLATION_TLS_CERT_FILE`, `TRANSLATION_TLS_KEY_FILE` | – | certificate chain and private key for HTTPS (PEM) |
| `TRANSLATION_SHUTDOWN_DELAY_SECONDS` | `0` | after SIGTERM: still answer, but report "not ready" |
| `TRANSLATION_SHUTDOWN_GRACE_SECONDS` | `8` | then take no new connections and finish running requests for so long |
| `TRANSLATION_DESKTOP_STORAGE` | `sqlite` | desktop mode: `sqlite`, `file` or `memory` |

## Deployment

Use HTTPS for everyone outside your own computer: set the two TLS variables, or put a proxy in front.

| Wanted | Settings, next to the TLS files |
|---|---|
| only HTTP | nothing; with TLS files: `TRANSLATION_HTTPS_ENABLED=false` |
| only HTTPS | nothing; the TLS files are enough |
| both | `TRANSLATION_HTTP_ENABLED=true`; HTTP on 8096, HTTPS on 8443 |

With both, HTTP is not redirected to HTTPS, and a browser logs in to each of them separately. Changes take effect
after a restart. Both off is refused. The desktop always uses HTTP inside of the computer.

### Podman and Docker

```bash
podman build -t uim-platform/translation .        # or: docker build …
podman run -p 127.0.0.1:8096:8096 -v translation-data:/data \
  -e TRANSLATION_JWT_SECRET="$(openssl rand -hex 32)" -e TRANSLATION_ADMIN_PASSWORD='choose a password' \
  uim-platform/translation
```

Only the API: `podman build --build-arg PROGRAM=service -t uim-platform/translation-service .`

With PostgreSQL: copy [.env.example](.env.example) to `.env`, fill it in and run `docker compose up -d --build`.

### Kubernetes

Push the image to your registry and enter it in [k8s/deployment.yaml](k8s/deployment.yaml). Copy
[k8s/secret.example.yaml](k8s/secret.example.yaml) to `k8s/secret.yaml` and fill it in.

```bash
for f in configmap secret deployment service; do kubectl apply -f k8s/$f.yaml; done
```

For PostgreSQL set `TRANSLATION_STORAGE: "postgres"` in the ConfigMap and `postgresUrl` in the Secret. The volume
for `/data` is then not needed. Keep one replica.

The liveness probe asks `/health/live`, so a failed database does not restart the pod; the readiness probe asks
`/health/ready`. When a pod ends, it reports "not ready" for 5 seconds before it stops taking requests.

### SAP BTP, Cloud Foundry

[manifest.yml](manifest.yml) deploys the image and the approuter, and names the two services to create first (XSUAA and
PostgreSQL). Users and roles then come from the role collections in
[approuter/xs-security.json](approuter/xs-security.json). The tenant comes from the token; onboarding other
subaccounts through the SaaS registry is not set up.

## Coming from version 1

| Version 1 | Version 2 |
|---|---|
| OpenUI5 app in `frontend/`, GtkD window | web console of the service; the same console in the desktop window |
| programs `uim-translation-cli` and `-gui` | `neko-translation-cli`; `neko-translation-desktop` |
| one snapshot file per collection in `TRANSLATION_DATA_DIR` | **not read**: enter the data again, or convert it to the format of *Import*. One file, or a database |
| invalid input answered with 422 | 400; 422 is for business rules |
| `targetLanguages` also as text `"de,fr"` | a JSON array, `["de","fr"]` |
| `TRANSLATION_JOB_INTERVAL`, `TRANSLATION_FRONTEND_DIR` | `TRANSLATION_JOB_INTERVAL_SECONDS`, none |
| scopes `TranslationViewer`, `Translator`, `TranslationAdmin` | `Read`, `Write`, `Admin`; assign the new role collections |
| `mta.yaml` | `manifest.yml` with the container image |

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
