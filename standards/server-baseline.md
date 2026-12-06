# Server baseline

Every server that runs part of an Org A or Org B app.

## Operating system

| Organization | OS | Mandatory access control |
|---|---|---|
| Org A | Ubuntu 24.04 LTS | AppArmor enforcing |
| Org B | Oracle Linux 9 (SQL Server on Windows Server) | SELinux enforcing |

- Moving to a new major OS release (Ubuntu 26.04, Oracle Linux 10) needs a written decision.
- SELinux and AppArmor are never turned off or set to permissive. Fix the policy instead.
- Services run from native packages. Docker is for local development only, never on servers.

## nginx

- Let's Encrypt (certbot) on public names (Org A); Org B uses its own certificate process.
- Each service gets its own DNS name, so moving it later is a DNS change.
- Rate limits on every public endpoint. Request bodies are size-capped.
- Regex `location` patterns containing braces are quoted.
- Every change goes through `nginx -t` and an install script that rolls back on failure.

## PHP version rule

**PHP 8.4 or later, and never more than two minor versions behind the newest PHP release.** Both conditions must hold.

Example: if 8.5 is the newest release, 8.4 and 8.5 are allowed (8.3 is within two versions but below the 8.4 minimum).
When 8.6 ships, 8.4 is still allowed; when 8.7 ships, 8.4 must move.

- Org A (Ubuntu): Ondřej Surý PPA, since Ubuntu 24.04 ships 8.3.
- Org B (Oracle Linux): AppStream module streams first; the Remi repository only when AppStream has no version that meets
  the rule.
- Plain PHP, no framework. One shared `lib/common.php` for config, database connection, JSON responses and errors.
  Input is validated in PHP before any SQL runs.

## SQL Server

- SQL Server 2025: Express for pilots and small apps, Standard for production.
- Apps call stored procedures only. No table access, no SQL built from strings.
- One login per role (ingest, admin site, reader, maintenance), each granted only its procedures.
- Clients connect by host name with `Encrypt=yes` and `TrustServerCertificate=no`.
- Numbered migrations that can run twice safely: `IF OBJECT_ID ... IS NULL` for tables, `CREATE OR ALTER` for procedures.
- Test scripts run in a transaction and always roll back: test database first, then production.
- A verified COPY_ONLY backup before every production change.
- Every data type has a written retention period, enforced by a purge procedure that runs on a schedule.

## Secrets

| Organization | Where secrets live |
|---|---|
| Org A | Root-only files (mode 600) on the host now; Azure Key Vault after the Azure move |
| Org B | `.env`-style files outside every web root, readable only by the app's service account |

Never on a command line, in a log, or in Git.

Certificate thumbprints are not secrets, but they stay out of code too: build and signing scripts read them from an
environment variable, so a new certificate needs no code change. The one exception is a deliberate public verification
pin (an installer that refuses a swapped certificate, a guide that shows technicians the value to compare): mark that
line `public-pin` in a comment, and `check-standard` lists it instead of failing.

## Backups and monitoring

| Organization | Rule |
|---|---|
| Org A | Required before an app counts as live: nightly database backup, a monthly restore test, the scheduled purge, and Uptime Kuma alerts for every public name |
| Org B | Out of scope: a separate Org B team runs uptime and backups. The scheduled purge is still the app's job |

## Host changes

- Deploy scripts (Bash) have `check`, `install`/`apply`, `verify` and `rollback` steps and refuse to run if a check fails.
  Files are staged, hash-checked, then installed with `sudo`.
- Each release has a deploy handoff listing each step, its command and the expected output.
- Changes to SSH, the firewall or the VPN run under a 20-minute rollback timer, cancelled only after a fresh login works.
- One session changes a host at a time. Ask before anything that can't be undone.
