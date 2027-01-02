# Self-service web interface (`/ui`)

Server-rendered with vibe.d Diet templates, styled with tabler.io 1.7.5 and made interactive with htmx. English and German.

## Pages

| Path | Page |
|---|---|
| `/ui/login`, `POST /ui/logout` | Sign-in and sign-out for directory users of the tenant |
| `/ui/` | Dashboard |
| `/ui/profile` | Profile (read-only, maintained by administrators / SCIM) |
| `/ui/settings` | Language, theme (light / dark / system), sidebar start state |
| `/ui/password` | Change password: current password plus the user's policy and history |
| `/ui/notifications` | Account events from the audit log |
| `/ui/search?q=` | Users and groups of the tenant |
| `/ui/help` | FAQ and keyboard shortcuts |

The layout has a collapsible left navigation (folds to an icon rail), a right side panel (account, recent activity, quick help), and a header with search, notifications, language, theme and a user panel (profile, settings, change password, sign out).

Shortcuts: `/` focuses the search, `[` toggles the navigation, `]` toggles the side panel.

## Architecture

```
views/web_*.dt, public/ui/web.{css,js}           templates and assets (compiled into the binary)
presentation/web/portal.d   WebPortalController  routes, session, CSRF, language
presentation/web/page.d     WebPage              view model, formatting
presentation/web/i18n.d     Translator           en / de texts
ports/usecases/web_portal.d IWebPortalService    driving port with plain DTOs
application/services/web_portal.d WebPortalService  adapter onto users, groups and audit-log use cases
```

The templates see only `WebPage` and the port DTOs, never domain entities.

**Adding a language:** add it to `webLanguages` and a column to every `add(...)` call in `i18n.d`. A missing text falls back to English.

## Configuration

| Key (`config/default.json`) | Environment | Default | |
|---|---|---|---|
| `webPath` | `IDENTITY_DIRECTORY_WEB_PATH` | `/ui` | `""` turns the interface off |
| `webAskTenant` | `IDENTITY_DIRECTORY_WEB_ASK_TENANT` | `false` | Tenant field on the sign-in page |
| `webSessionIdleMinutes` | `IDENTITY_DIRECTORY_WEB_SESSION_IDLE_MINUTES` | `30` | Idle sign-out |
| `webSecureCookies` | `IDENTITY_DIRECTORY_WEB_SECURE_COOKIES` | `false` | Set to `true` behind HTTPS |
| `webTrustForwardedFor` | `IDENTITY_DIRECTORY_WEB_TRUST_FORWARDED_FOR` | `false` | Client IP for the audit log from `X-Forwarded-For` |

## Security

- Sign-in goes through `IManageUsersUseCase.authenticate`, so lockout and audit apply. The error message is the same for an unknown user and a wrong password.
- Signing in starts a new session id. Session cookies are `HttpOnly` and `SameSite=Strict` and are scoped to `webPath`. Every POST also checks a per-session CSRF token.
- A user who is locked, deactivated or deleted loses the session on the next request. A password change ends the session.
- Users whose password must be changed can reach only the password and help pages.
- `next` and `back` redirect targets must be paths below `webPath`.
- Sessions live in vibe.d's `MemorySessionStore`. It is per process and has no expiry of its own, so restarting the service signs everyone out. With several instances, use sticky sessions or a shared store such as Redis.
