
The service now has separate switches for HTTP and HTTPS, so you can run either one or both at once. All tests pass, and I confirmed each combination on the real server.

The Translation Hub service now covers the main SAP BTP Translation Hub features and answers requests in the format of SAP's own APIs. The translation engine is still simulated (a small built-in dictionary), so real translations need a real provider connected.

All tests pass, including new ones for every feature below, and all five programs build. I also tried the main console steps in a browser and translated a real Word and a real Excel file; LibreOffice opens both results. That check found a bug that made translated Office files unreadable, now fixed and tested.

**What's new**

- **Company MLTR:** you upload your company's existing translations as XLIFF 1.2 files and activate them. Projects that select the MLTR use them before any other provider.
- **File projects:** you upload `.properties`, JSON, XLIFF, Android or iOS files and download the translations as a ZIP. When you upload a file again, unchanged texts keep their translations.
- **Post-editing and review:** projects can require either step, and a text can be sent back for post-editing.
- **Documents:** HTML, XLIFF, Word, PowerPoint and Excel keep their structure, and a missing source language is detected. I haven't tested PowerPoint with a real file.
- **SAP-style APIs:** these are [software translation](source/uim/platform/translation/presentation/http/controllers/software.d) under `/translationhub/api/v2` and [document translation](source/uim/platform/translation/presentation/http/controllers/documents.d) under `/document-translation/api/v1`.

The console, REST, OData and command line client have the new functions where they apply, with messages in all 30 languages. I wrote those translations myself, so have native speakers check the ones that matter to you.

**Limits**

- **Git and ABAP projects** still can't connect to their systems, so nothing can be pushed back to them.
- **PDF** is not supported.
- **Office texts** are translated piece by piece, so a sentence with one bold word becomes three pieces.
- **SAP's guide leaves some details open.** I assumed the `code` field in the document API's language list, the `Source-Language` header, and HTTP status codes where I had no SAP code. Check these before you connect an existing SAP client.

Nothing is committed. I also added the new paths to the [approuter routes](approuter/xs-app.json), not tested on BTP, and updated the [README](README.md) and the architecture docs.

Sources: [User Guide PDF](https://help.sap.com/doc/392c858a3cc8489d993d1abc060b642c/Cloud/en-US/SAP_Translation_Hub_EN.pdf), [Translate Method V2](https://help.sap.com/docs/translation-hub/sap-translation-hub/translate-method), [Overview March 2026](https://d.dam.sap.com/x/W5HeAcF/SAP_Translation_Hub_Overview_2026.pdf?rc=19&inline=true), [Document tutorial](https://developers.sap.com/tutorials/sth-document-translation-apihub)


| You want   | Set                                                                                                       |
| ---------- | --------------------------------------------------------------------------------------------------------- |
| Only HTTP  | nothing (the default); if certificate files are configured: `TRANSLATION_HTTPS_ENABLED=false`           |
| Only HTTPS | just the two certificate files, `TRANSLATION_TLS_CERT_FILE` and `TRANSLATION_TLS_KEY_FILE`, as before |
| Both       | the certificate files and `TRANSLATION_HTTP_ENABLED=true`; HTTP on 8096, HTTPS on 8443                  |

- **HTTPS port:** change it with `TRANSLATION_HTTPS_PORT`. HTTPS on its own uses the normal port (8096) unless you set this.
- **Config file:** the same settings are in [config/default.json](config/default.json) as `httpEnabled`, `httpsEnabled` and `httpsPort`.
- **Existing setups** behave as before if you set neither switch.
- **Mistakes stop the start** with a message naming the setting: both off, HTTPS without a certificate, or a value other than `true` or `false`. HTTP never opens next to HTTPS unless you ask for it.
- **Changes need a restart**; there is no on/off button in the web console.
- **With both on**, HTTP isn't redirected to HTTPS, and a browser signs in to each separately.
- **The desktop program** always uses HTTP, only inside your own computer.

If you use HTTPS on its own port in Docker, Podman or Kubernetes, you also need to publish that port. I updated the containers' health check but haven't built an image, and the Kubernetes files still open only 8096.

The main changes are in [config.d](source/uim/platform/translation/infrastructure/configuration/config.d) and [host.d](source/uim/platform/translation/composition/host.d), and the [README](README.md) describes the settings. Nothing is committed.
