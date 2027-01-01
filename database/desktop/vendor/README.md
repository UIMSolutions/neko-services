# Vendored front-end assets of hdb-admin

Compiled into `hdb-admin` (string imports), so the desktop client works without network access to a CDN.

| File | Source | Version | License |
|---|---|---|---|
| `tabler.min.css` | https://cdn.jsdelivr.net/npm/@tabler/core@1.7.5/dist/css/tabler.min.css | 1.7.5 | MIT, © The Tabler Authors |
| `htmx.min.js` | https://cdn.jsdelivr.net/npm/htmx.org@2.0.11/dist/htmx.min.js | 2.0.11 | 0BSD, © Big Sky Software |
| `icons/*.svg` | https://cdn.jsdelivr.net/npm/@tabler/icons@3.52.0/icons/outline/ | 3.52.0 | MIT, © Paweł Kuna |

The SVG icons are reduced to one line each: whitespace collapsed, the class set to `icon`, the empty bounding-box
path removed. To add an icon, download it from the URL above, apply the same reduction and add its name to
`icons` in `source/neko/database/presentation/gui/views/html.d`.
