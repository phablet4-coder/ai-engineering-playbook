# Server baseline

This file applies to each server that runs a part of an Org A or Org B app.

## Operating system

| Organization | OS | Mandatory access control |
|---|---|---|
| Org A | Ubuntu 24.04 LTS | AppArmor enforcing |
| Org B | Oracle Linux 9 (SQL Server on Windows Server) | SELinux enforcing |

- A move to a new major OS release (Ubuntu 26.04, Oracle Linux 10) must have a written decision.
- Never turn off SELinux or AppArmor. Never set them to permissive. Fix the policy instead.
- Services run from native packages. Use Docker for local development only, never on servers.

## nginx

- Use Let's Encrypt (certbot) on public names (Org A). Org B uses its own certificate process.
- Give each service its own DNS name. Then a later move of the service is a DNS change.
- Put rate limits on each public endpoint. Limit the size of request bodies.
- Put quotes around regex `location` patterns that contain braces.
- Send each change through `nginx -t` and an install script that does a rollback if the change fails.

## PHP version rule

**PHP 8.4 or later, and never more than two minor versions behind the newest PHP release.** The two conditions must be
true.

Example: if 8.5 is the newest release, 8.4 and 8.5 are allowed. 8.3 is in the two-version range, but it is below the
8.4 minimum. When 8.6 is released, 8.4 is still allowed. When 8.7 is released, apps on 8.4 must move.

- Org A (Ubuntu): use the Ondřej Surý PPA, because Ubuntu 24.04 has 8.3.
- Org B (Oracle Linux): use AppStream module streams first. Use the Remi repository only when AppStream has no version
  that meets the rule.
- Plain PHP, no framework. One shared `lib/common.php` for config, database connection, JSON responses and errors.
  Validate input in PHP before any SQL runs.

## SQL Server

- SQL Server 2025: Express for pilots and small apps, Standard for production.
- Apps call stored procedures only. No table access, no SQL made from strings.
- One login for each role (ingest, admin site, reader, maintenance). Each login gets permission for its own procedures
  only.
- Clients connect by host name with `Encrypt=yes` and `TrustServerCertificate=no`.
- Use numbered migrations that can safely run two times: `IF OBJECT_ID ... IS NULL` for tables, `CREATE OR ALTER` for
  procedures.
- Test scripts run in a transaction and always do a rollback. Run them on the test database first, then on production.
- Make a verified COPY_ONLY backup before each production change.
- Each data type has a written retention period. A purge procedure that runs on a schedule enforces it.

## Secrets

| Organization | Where secrets live |
|---|---|
| Org A | Root-only files (mode 600) on the host now; Azure Key Vault after the move to Azure |
| Org B | `.env`-style files outside each web root. Only the service account of the app can read them |

Never put secrets on a command line, in a log or in Git.

Certificate thumbprints are not secrets, but keep them out of code too. Build and signing scripts read them from an
environment variable. Thus a new certificate needs no code change.

There is one exception: a deliberate public verification pin. Examples are an installer that refuses a swapped
certificate, and a guide that shows technicians the value to compare. Mark that line `public-pin` in a comment. Then
`check-standard` lists the line and does not fail.

## Backups and monitoring

| Organization | Rule |
|---|---|
| Org A | Required before an app is live: nightly database backup, a monthly restore test, the scheduled purge, and Uptime Kuma alerts for each public name |
| Org B | Out of scope: a different Org B team operates uptime and backups. The scheduled purge is still the job of the app |

## Host changes

- Deploy scripts (Bash) have `check`, `install`/`apply`, `verify` and `rollback` steps. They do not run if a check
  fails. They stage the files, check the hashes, then install the files with `sudo`.
- Each release has a deploy handoff. It lists each step, its command and the expected output.
- Run changes to SSH, the firewall or the VPN under a 20-minute rollback timer. Cancel the timer only after a new login
  works.
- Only one session at a time changes a host. If you cannot undo an action, ask before you do it.
