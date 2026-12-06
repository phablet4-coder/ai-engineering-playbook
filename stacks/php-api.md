# Stack: PHP API (Docker)

ASSUMED defaults. Edit anything that does not match how you build.

- `declare(strict_types=1);` in every file, PSR-12 style.
- Framework: plain PHP by default. If the project uses Slim or Laravel, say so in its `CLAUDE.md`, "This project". Org A and Org B: plain PHP, stored procedures only (`standards/shape-web.md`).
- API is OpenAPI first. `api/openapi.yaml` is the contract. Endpoints match it exactly.
- Database: PDO with prepared statements only. Never build SQL by string concatenation.
- Validate all input at the edge. Return consistent JSON errors: `{ "error": { "code": "...", "message": "..." } }`.
- Config from environment variables. Never hardcode secrets.
- Tests: PHPUnit. One test per acceptance criterion. Run after each file.
- Docker: one service per container. App code is mounted in dev and copied in the image build.
- No new Composer packages unless the task lists them.
- Version: PHP 8.4 or later, and never more than two minor versions behind the newest PHP release. Both must hold.
- Writes: upsert (`INSERT ... ON CONFLICT ... DO UPDATE` on Postgres, `MERGE` on SQL Server), never check-then-insert. Two writes for one change go in one transaction.
- Deploy: reload PHP-FPM after every deploy (`systemctl reload php*-fpm`); opcache serves old code otherwise.
