# Security checks

## Before every pull request or version build

Core rule 21. A version build is a release, a tag, an app store or TestFlight build, or a deploy. Claude Code or Antigravity does this, from the project folder. The local model never does it.

1. **Tests:** run the project's test command (CLAUDE.md, "This project"). It must exit 0.
2. **Scan:** with Docker running, run `pwsh .ai/tools/security-scan.ps1`. It must exit 0.
   - If the project has no `.ai/tools/`, run `pwsh ~/github/ai-playbook/tools/security-scan.ps1 -Path .`.
   - Fix what fails (part 1 below).
   - For a false alarm, propose an entry in `.security-accepted.json` with its reason, and `approvedBy` and `approvedOn` empty. Only the user fills those in. Never fill them in yourself.
3. **Probe the running app** (an app with web pages or an API): start it in its local Docker container and run `pwsh .ai/tools/security-probe.ps1` against it (part 2 below). It must exit 0.
   - Always before a version build.
   - Before a pull request when the change touches pages, routes, sign-in, sessions, cookies, error handling or database code.
   - Only ever against the local container: never a test site, a staging server or production.
4. **Review the diff:**
   - Claude Code runs `/security-review`.
   - Antigravity reviews as security auditor, if the project's GEMINI.md gives it that role.
   - Record each finding as fixed, won't fix (with the reason) or follow-up.
5. **Version builds only, the deep audit:**
   - The last audit (part 4) must be under 3 months old.
   - It must have no open critical or high finding.
   - Otherwise run a `quick` audit, at least on what changed since the last one, and fix critical and high first.
6. **Report** it in the pull request description (or in the release notes for a build):
   - the scan and probe result line for each part, with the date
   - the review summary
   - the audit date and run number

   Never paste the full reports: they describe real weaknesses.
7. **If a step cannot run**, stop. Say which step and why (for example "Docker is not running"), and do not open the pull request or start the build. A skipped step is never a pass (core rule 12).

## What you need

- **Docker** running (Docker Desktop on Windows and macOS, Docker Engine on Linux), and **PowerShell 7** (`pwsh`). Nothing else is installed on the computer: every scanner runs in a container.
- **Disk space:** the images are downloaded the first time each part runs, about 4.5 GB in all. ZAP is most of it (about 3.5 GB); the scan's three images are under 1 GB.
- **Internet access** the first time (to download the images), and on every scan for osv.dev and semgrep's rules. The probe sends nothing outside the computer: it only talks to the local container.
- **Linux:** Docker Engine 20.10 or later. The probe reaches `localhost` through `host-gateway`; see part 2 for ports published on `127.0.0.1`.
- **The `sql` part of the scan** needs only `pwsh`, not Docker.

## The tools and where they come from

| Tool | Used for | Source | Version |
|---|---|---|---|
| gitleaks | Secrets in git history | https://github.com/gitleaks/gitleaks | `ghcr.io/gitleaks/gitleaks:v8.30.1` |
| osv-scanner (Google) | Vulnerable dependencies, every ecosystem | https://github.com/google/osv-scanner | `ghcr.io/google/osv-scanner:v2.7.1` |
| semgrep | Unsafe code patterns, `p/default` rules | https://github.com/semgrep/semgrep | `semgrep/semgrep:1.188.0` |
| The scan's `sql` part | Dynamic SQL, `xp_cmdshell` and over-broad grants in database code; queries built by joining strings in PHP and Python | This playbook, `tools/security-scan.ps1` | |
| OWASP ZAP | Testing the running app: passive baseline, active attacks, OpenAPI scan | https://github.com/zaproxy/zaproxy | `ghcr.io/zaproxy/zaproxy:2.17.1` |
| curl | The probe's cookie and error-page checks | https://github.com/curl/curl-container | `curlimages/curl:8.23.0` |
| security-audit skill (Cloudflare) | Deep audit with independent verification | https://github.com/cloudflare/security-audit-skill | commit `c1c8a8c`, pinned in `scripts/install.ps1` |
| `/security-review` | Claude Code's review of the diff | Built into Claude Code | |
| actions/checkout | The CI workflow's checkout | https://github.com/actions/checkout | v7.0.1, pinned by commit |

Every image is pinned by tag **and digest** (`image:tag@sha256:...`) in `tools/security-scan.ps1` and `tools/security-probe.ps1`, so a tag moved on the registry cannot change what runs. The skill is pinned in `scripts/install.ps1`. To move one:
1. Read what changed in the new version.
2. Get the new digest: `docker buildx imagetools inspect <image>:<tag>` (the `Digest:` line).
3. Update the tag and the digest in a pull request.
4. Run the scan (or the probe) on two projects.

MCP servers that help when writing code, though they are not security checks: `decisions/mcp-servers.md` (Microsoft Learn, AWS Knowledge, Azure pricing, the Docker MCP Toolkit). Suggested but not adopted yet:
- Context7, for current library docs
- Playwright (Microsoft), for checking a web page in a headless browser
- the Bicep schemas in the Azure MCP Server

## The four layers

Four layers, from cheapest to deepest. The first runs on every change, the second on the running app, the third on every pull request, the fourth before a release.

| Layer | What | When | Who |
|---|---|---|---|
| 1. Scan | `.ai/tools/security-scan.ps1`: secrets (gitleaks), dependencies (osv-scanner), code patterns (semgrep), database code (`sql`) | Before every pull request, and in GitHub Actions on every pull request, every push to `main` and every Monday | Claude Code runs it; CI repeats it |
| 2. Probe | `.ai/tools/security-probe.ps1`: the running app in its local Docker container, through OWASP ZAP and curl | Before every version build, and before a pull request that touches pages, routes, sign-in, sessions or database code | Claude Code runs it |
| 3. Review | Claude Code's security review of the diff, and in projects where `GEMINI.md` says so, Antigravity as security auditor | Every pull request | Claude Code, Antigravity |
| 4. Audit | Cloudflare's `security-audit` skill: a whole-repo audit where a second agent tries to disprove every finding | Before a major release, after large auth or payment changes, about every quarter for a live app | Claude Code, on request |

The local model takes no part in any of them, and never gets a security fix (`decisions/tool-roles.md`).

## 1. The scan

From the project folder, in `pwsh`, with Docker running:

```powershell
pwsh .ai/tools/security-scan.ps1
```

| Part | Tool (pinned) | Fails on | Reported only |
|---|---|---|---|
| `secrets` | gitleaks | Any secret anywhere in git history | |
| `deps` | osv-scanner | A score of 7.0 or more (high, critical) in a package that ships | Lower scores, and dev-only packages |
| `code` | semgrep, `p/default` rules | ERROR | WARNING, INFO |
| `sql` | the script itself (no Docker) | See below | See below |

Exit code 0 means nothing fails, 1 means findings fail, 2 means the scan could not run. `-Only secrets,deps` runs some parts; `-Only sql` runs without Docker.

- Nothing goes into the repo. The full reports go to a temp folder, and the summary says where. Keep them private: they describe real weaknesses.
- What leaves the machine: package names and versions (to osv.dev), and semgrep's rule download, with metrics off. No source code.

### The `sql` part

"Stored procedures only" stops SQL being built in PHP, but a procedure that builds a string and runs it can still be injected. This part reads every `.sql`, `.php` and `.py` file the project tracks (not `vendor/`, `node_modules/`, `dist/`, `build/` or a virtual environment). Comments in `.sql` files are ignored.

| Id | Where | Fails on |
|---|---|---|
| `exec-dynamic` | `.sql` | `EXEC(...)` or `EXECUTE(...)`: runs a string as SQL with no parameters |
| `dynamic-sql-concat` | `.sql` | In a file that runs dynamic SQL, a variable joined into SQL text with `+` (other than the variable being built, `QUOTENAME()`, or a cast to a number or date); `sp_executesql N'...' + @x`; PostgreSQL `EXECUTE ... \|\|` or `format()` with `%s` |
| `xp-cmdshell` | `.sql` | `xp_cmdshell` anywhere |
| `grant-high-privilege` | `.sql` | Adding a login to `db_owner`, `db_ddladmin`, `db_securityadmin`, `db_accessadmin` or `sysadmin`; `GRANT ALL`, `CONTROL`, `IMPERSONATE`, `ALTER ANY`, `TAKE OWNERSHIP`; PostgreSQL `SUPERUSER` |
| `sql-concat-php` | `.php` | A `sqlsrv_query`, `sqlsrv_prepare`, `odbc_exec`, `odbc_prepare`, `mysqli_query`, `pg_query`, `->query`, `->prepare` or `->exec` call whose SQL text joins in a variable (`.` or `"...$x..."`) |
| `sql-concat-py` | `.py` | `.execute()` or `.executemany()` with an f-string, `%`, `+` or `.format()` |

Reported, to check by hand (they do not fail):
- `sp_executesql`: check the statement is built only from fixed text and `QUOTENAME()`, and every value is passed as a parameter.
- `prepare-from` (MySQL `PREPARE ... FROM`): the same check, with values passed through `EXECUTE ... USING`.
- `grant-table`: `GRANT SELECT, INSERT, UPDATE or DELETE ON` a table, or `db_datareader` or `db_datawriter`. Where the standard is stored procedures only, the app login gets `EXECUTE` and nothing else.

The safe shape, for SQL Server:

```sql
DECLARE @sql NVARCHAR(MAX) = N'SELECT * FROM dbo.people WHERE id = @id ORDER BY ' + QUOTENAME(@col);
EXEC sp_executesql @sql, N'@id INT', @id = @id;
```

The check reads line by line, so it can miss a string built across many lines or in another procedure. The probe (part 2) and the review (part 3) are the backstop.

### Set it up in a project
1. Sync the playbook (`scripts/sync-playbook.ps1`) so `.ai/tools/security-scan.ps1` is there.
2. Copy `.ai/templates/github/security-scan.yml` to `.github/workflows/security-scan.yml`.
3. Run the scan. Fix or accept each failing finding (below) until it passes.
4. Add the scan to `CLAUDE.md`, "This project": the command, and the result with the date.

### When it fails
- **A secret:**
  1. If it ever worked, treat it as leaked: revoke it and issue a new one first.
  2. Then remove it from the code.
  3. Rewriting history does not undo a leak, so the revoke step is the one that matters.
  4. A value that is public on purpose, such as a key every browser receives, can be accepted. Say why.
- **A vulnerable package:**
  1. Upgrade it, then run the tests.
  2. If no fix exists, or the vulnerable code path is never used, accept it with that reason and a review date of 3 months or less.
- **A code finding:**
  1. Read the code. If it is real, write a failing test, then fix it, in Claude Code or Antigravity.
  2. If it is a false alarm, accept it and say why.
- **A database code finding:** pass each value as a parameter (`sp_executesql` with a parameter list, `?` placeholders in PHP, placeholders in Python), and wrap names (a column to sort by) in `QUOTENAME()` after checking them against a fixed list. Give the app login `EXECUTE` only.

### Accepting a finding
Write it in `.security-accepted.json` at the project root. Commit the file. The scan and the probe both read it. Each entry needs every field:

```json
{
  "accepted": [
    {
      "tool": "semgrep",
      "id": "tainted-sql-string",
      "file": "web/admin/pages/rules.php",
      "reason": "The value is cast to int on line 18 before it reaches the query.",
      "approvedBy": "A. Owner",
      "approvedOn": "2026-12-04",
      "reviewBy": "2027-06-04"
    }
  ]
}
```

- `tool`: `gitleaks`, `osv`, `semgrep` or `sql` (the scan); `zap` or `probe` (the probe).
- `id`:
  - gitleaks: the rule id.
  - osv: the advisory id, a GHSA or CVE number.
  - semgrep: the last part of the rule id.
  - sql and probe: the id the summary prints, such as `dynamic-sql-concat` or `cookie-httponly`.
  - zap: the plugin id the summary prints, such as `10038`.
- `file`: the path as the scan prints it. It is optional for `osv`. For `probe`, the cookie name (cookie checks) or the path (error-page checks). Leave it out for `zap`.
- `package`: for `osv`, the package name. Optional.
- `reviewBy`: at most 6 months away, and 3 for a package. After that date the entry accepts nothing until someone checks it again.
- The scan and the probe warn about an entry that matches nothing (fixed, or misspelled). Remove it.
- Only the user approves an entry. An agent proposes one by writing it with `approvedBy` and `approvedOn` empty, plus its reason. The scan treats an incomplete entry as accepting nothing, so it keeps failing until the user reads the reason and fills in both fields.

## 2. The probe (the running app)

The scan reads code. The probe tests the app while it runs, the way an attacker would see it. It only ever tests a **local Docker container**: the target must be `localhost`, or a container on the Docker network you name. Anything else is refused.

### Run it

1. Start the app's containers, as for development (`docker compose up -d`). Use a throwaway database for the `active` and `api` parts: they send junk into every form and operation.
2. Find the app's address. Two ways:
   - **By container name (works on every OS, recommended):** `docker network ls` shows the compose network, usually `<folder>_default`; the compose service name is the host. For example, service `web` on port 80:

     ```powershell
     pwsh .ai/tools/security-probe.ps1 -Target http://web:80 -Network myapp_default -Paths /login.php,/api/items
     ```
   - **By localhost port** (Windows and macOS with Docker Desktop):

     ```powershell
     pwsh .ai/tools/security-probe.ps1 -Target http://localhost:8080 -Paths /login.php,/api/items
     ```

     On Linux, a port published on `127.0.0.1` (as `checklists/project-setup.md` asks) cannot be reached from another container. Use the container name instead.
3. Read the summary. Exit code 0 means nothing fails, 1 means findings fail, 2 means the probe could not run (Docker not running, nothing answering at the address, a target that is not local).

Run it from the project folder, so it finds `.security-accepted.json` (or give `-Path <project folder>`).

| Part | What it does | Fails on | Reported only | Time |
|---|---|---|---|---|
| `passive` (default) | ZAP baseline: crawls the app for `-Minutes` (default 1) and reads every response. Sends no attacks | ZAP alerts of high or medium risk | Low and informational alerts | About 30 seconds plus the crawl |
| `checks` (default) | curl: the home page and each `-Paths` entry, each again with a quote in a parameter, and two pages that do not exist | A cookie without `HttpOnly` or `SameSite` (or `SameSite=None` without `Secure`); a cookie without `Secure` over HTTPS; a database error (`SQLSTATE`, ODBC, SQL Server, PDO, MySQL, psycopg, SQLAlchemy, Oracle) or a stack trace or PHP error in any response | A cookie without `Secure` over plain http | Seconds |
| `active` | ZAP full scan: crawls, then attacks every page and form (SQL injection, cross-site scripting, path traversal and more) | As `passive` | As `passive` | Minutes to an hour, by app size |
| `api` | ZAP API scan: attacks every operation in an OpenAPI file, `-ApiSpec <file>` | As `passive` | As `passive` | Minutes |

- `-Only passive,checks` is the default, with `api` added when `-ApiSpec` is given. `-Only active,api,checks` for a release.
- `-ApiSpec`: a local OpenAPI file (for example `api/openapi.yaml`). Its `servers` address is replaced with the target.
- `-Paths`: the pages worth checking for error leaks, especially ones that take an id or a search (`/item.php?id=1`, `/api/items`).
- The reports (ZAP's HTML and JSON, and the logs) go to a temp folder, and the summary says where. Keep them private, as for the scan.

### Signed-in pages

The crawl only sees what a signed-out visitor sees. To test signed-in pages, sign in as a **test account** in a browser, copy its session cookie (or token), and pass it through an environment variable:

```powershell
$env:PROBE_AUTH = 'Cookie: PHPSESSID=<value>'      # or 'Authorization: Bearer <token>'
pwsh .ai/tools/security-probe.ps1 -Target http://web:80 -Network myapp_default -AuthHeaderEnv PROBE_AUTH
Remove-Item Env:PROBE_AUTH
```

The value goes to the containers through the environment and a temp file that is deleted afterwards, never on a command line. Use a test account in the local database, never a real person's.

### When it fails

- **A database error or stack trace in a page:** the app must log the detail and show a plain error page. PHP: `display_errors=Off` in the container's `php.ini`, and catch database errors where the query runs. Python: debug mode off. Then look at why a quote reached the database as SQL (the scan's `sql` part, and the review).
- **A cookie flag:** set them where the session starts. PHP: `session.cookie_httponly=1`, `session.cookie_samesite=Lax` (or `Strict`), and `session.cookie_secure=1` wherever the app is served over HTTPS. Other cookies: the same flags in `setcookie()`'s options. A cookie that page scripts must read (rare) can be accepted, with the reason.
- **A ZAP alert:** open the HTML report, find the alert, and read its description and the URLs. Missing headers (Content-Security-Policy, X-Frame-Options or `frame-ancestors`) belong in the nginx config (`core/web-security.md`). An alert that does not apply can be accepted by its plugin id, with the reason.

### What the probe cannot find

No scanner knows who should see what. **Access control** is tested in each project, with the project's own tests, because only the project knows its roles. For every app with sign-in:

1. Create one test account per role in the local or test database (never real people).
2. Write tests that sign in as each role and request every protected page and API operation, including other users' records by id (`/invoice.php?id=<someone else's>`). Each must answer as the role allows: the page, or 403 or 404.
3. Include changes, not just reads: a lower role posting to an admin form, a user saving another user's record.
4. Run them with the project's tests (step 1 of the checklist), in Docker.

## 3. The review

Claude Code's `/security-review` on the diff of every pull request, and Antigravity as security auditor where the project's `GEMINI.md` says so. Record each finding as fixed, won't fix (with the reason) or follow-up.

## 4. The audit (Cloudflare's skill)

Installed per machine by `scripts/install.ps1 -SecurityAudit`, which `scripts/bootstrap.sh` also runs. It goes into `~/.claude/skills/security-audit`, pinned to a reviewed commit.

How to run it, in Claude Code from the project folder:
1. Commit or stash first, so the audit names one commit.
2. Ask for the scope and profile. For example: "Run a full security audit of this repo, quick profile, scoped to sign-in and payments: `<paths>`." Use:
   - `quick` for a first look or one area
   - `standard` for a release
   - `deep` for a live app handling money or sign-in
3. Set a budget for a large repo, for example "at most 30 agents". Every phase uses agents, and a `standard` run on a large repo is expensive.
4. One run finds about half of what repeated runs find (Cloudflare's own figure). Run it again after fixes, and before calling an app clear.

Reports go to `~/security-audit-skill/<repo>/run-<N>/`, outside the repo:
- Keep them there.
- Never commit them, paste them into a pull request, or send them to the local model.
- `REPORT.md` is the summary.
- `NEEDS-VALIDATION.md` lists what source alone could not settle. The probe, run against the local container, can settle some of it.

Each `confirmed` finding becomes a task:
1. Create `.ai/tasks/<id>-<name>.md`.
2. Write a failing test that shows the problem.
3. Fix it in Claude Code or Antigravity on its own branch.
4. Review it, as for any pull request.

Fix critical and high before the next release.

### Updating the audit skill
`install.ps1` holds the pinned commit. To move it:
1. Read the diff between the pinned commit and the new one in `cloudflare/security-audit-skill`, looking for new network calls, new commands, and instructions to send data anywhere.
2. Change `$AuditSkillCommit` in a pull request that says what changed.
3. Run `install.ps1 -SecurityAudit` on each machine.
