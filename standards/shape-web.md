# Web apps

This is the default shape of Org B. It is also the shape of the staff web side of Org A apps.

## Stack

| Layer | Tool | Rule |
|---|---|---|
| Server OS | Ubuntu 24.04 (Org A), Oracle Linux 9 (Org B) | See `server-baseline.md` |
| Web server | nginx | TLS, routing, rate limits, auth checks |
| Language | PHP | 8.4 or later, never more than two minor versions behind the newest (`server-baseline.md`) |
| Framework | None | Plain PHP; this overrides "set per project" in `stacks/php-api.md` |
| Database | SQL Server 2025 | Stored procedures only, one login for each role |
| DB driver | `pdo_sqlsrv` + Microsoft ODBC Driver 18 | `Encrypt=yes`, `TrustServerCertificate=no` |
| UI | Tabler, from the fork; the app serves it | See `ui-appearance.md` |
| Sign-in | For each organization | See `identity.md` |

## Structure

- One shared `lib/common.php` for config, database connection, JSON responses and errors.
- One file for each API endpoint under `public/api/v1/`. Use versioned paths. Changes are additive.
- Pages are server-rendered PHP that use the Tabler layout. The bundled scripts of Tabler are allowed. Keep the
  JavaScript of the app to a minimum.
- Config and secrets are outside the web root (`server-baseline.md`).
- If devices or other apps call a product, the product has one written API contract (for example, a versioned upload
  envelope). You can add OpenAPI, but the written contract is the source of truth.

## Environments

Each web app has a **test site** and a **production site**. Each site has its own database. Send changes to the test
site first. Run database scripts on the test site first, then on production.

## Appearance

Each web app ships with the appearance settings in `ui-appearance.md`. These are admin defaults as a site setting in
SQL Server, personal changes in the browser, and the approved palette only.
