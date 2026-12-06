# Web apps

Org B's default shape, and the staff web side of Org A apps.

## Stack

| Layer | Tool | Rule |
|---|---|---|
| Server OS | Ubuntu 24.04 (Org A), Oracle Linux 9 (Org B) | See `server-baseline.md` |
| Web server | nginx | TLS, routing, rate limits, auth checks |
| Language | PHP | 8.4 or later, never more than two minor versions behind the newest (`server-baseline.md`) |
| Framework | None | Plain PHP; this overrides "set per project" in `stacks/php-api.md` |
| Database | SQL Server 2025 | Stored procedures only, one login per role |
| DB driver | `pdo_sqlsrv` + Microsoft ODBC Driver 18 | `Encrypt=yes`, `TrustServerCertificate=no` |
| UI | Tabler, from the fork, served by the app | See `ui-appearance.md` |
| Sign-in | Per organization | See `identity.md` |

## Structure

- One shared `lib/common.php` for config, database connection, JSON responses and errors.
- One file per API endpoint under `public/api/v1/`. Versioned paths; changes are additive.
- Pages are server-rendered PHP using Tabler's layout. Tabler's bundled scripts are allowed; the app's own JavaScript
  stays minimal.
- Config and secrets live outside the web root (`server-baseline.md`).
- One written API contract per product if devices or other apps call it (for example, a versioned upload envelope). OpenAPI may
  be added, but the written contract is the source of truth.

## Environments

Every web app has a **test site** and a **production site**, each with its own database. Changes go to test first;
database scripts run on test first, then production.

## Appearance

Every web app ships the appearance settings in `ui-appearance.md`: admin defaults saved as a site setting in SQL Server,
personal changes in the browser, approved palette only.
