# Security checks

## Before every pull request or version build

This is core rule 21. A version build is a release, a tag, an app store or TestFlight build, or a deploy. Claude Code
or Antigravity does the security check from the project folder. The local model never does it.

1. **Tests:** run the project's test command (CLAUDE.md, "This project"). It must exit 0.
2. **Scan:** make sure that Docker runs. Then run `pwsh .ai/tools/security-scan.ps1`. It must exit 0.
   - If the project has no `.ai/tools/`, run `pwsh ~/github/ai-playbook/tools/security-scan.ps1 -Path .`.
   - Fix the failures (part 1 below).
   - For a false alarm, propose an entry in `.security-accepted.json`. Give its reason, and keep `approvedBy` and
     `approvedOn` empty. Only the user writes those two fields. Never write them yourself.
3. **Probe the running app** (an app with web pages or an API): start the app in its local Docker container. Then run
   `pwsh .ai/tools/security-probe.ps1` against it (part 2 below). It must exit 0.
   - Do this before every version build.
   - If the change touches pages, routes, sign-in, sessions, cookies, error handling or database code, do it before
     the pull request.
   - Use it only against the local container. Never use it against a test site, a staging server or production.
4. **Review the diff:**
   - Claude Code runs `/security-review`.
   - If the project's GEMINI.md gives Antigravity the security auditor role, Antigravity reviews as security auditor.
   - Record each finding as fixed, won't fix (with the reason) or follow-up.
5. **Version builds only, the deep audit:**
   - The last audit (part 4) must be less than 3 months old.
   - It must have no open critical or high finding.
   - If not, run a `quick` audit, at minimum on the changes since the last audit. Fix the critical and high findings
     first.
6. **Report** the result in the pull request description (or in the release notes for a build):
   - the commit SHA you checked
   - the scan and probe result line for each part, with the date
   - the review summary
   - the audit date and run number

   Repeat the applicable checks if the code changes. Keep the full reports private.
7. **If a step cannot run**, stop. Say which step cannot run, and why (for example "Docker is not running"). Do not
   open the pull request or start the build. A step that you skip is never a pass (core rule 12).

## What you need

- **Docker** (Docker Desktop on Windows and macOS, Docker Engine on Linux), which must run, and **PowerShell 7**
  (`pwsh`). You install nothing else on the computer, because every scanner runs in a container.
- **Disk space:** about 4.5 GB in total. Each part downloads its images the first time that it runs. ZAP is most of it
  (about 3.5 GB). The three images of the scan are less than 1 GB.
- **Internet access** the first time (to download the images). Each scan also needs it for osv.dev and the semgrep
  rules. The probe sends nothing outside the computer. It connects only to the local container.
- **Linux:** Docker Engine 20.10 or later. The probe gets access to `localhost` through `host-gateway`. For ports
  published on `127.0.0.1`, see part 2.
- **The `sql` part of the scan** needs only `pwsh`, not Docker.

## The tools and where they come from

| Tool | Used for | Source | Version |
|---|---|---|---|
| gitleaks | Secrets in git history | https://github.com/gitleaks/gitleaks | `ghcr.io/gitleaks/gitleaks:v8.30.1` |
| osv-scanner (Google) | Vulnerable dependencies, every ecosystem | https://github.com/google/osv-scanner | `ghcr.io/google/osv-scanner:v2.7.1` |
| semgrep | Unsafe code patterns, `p/default` rules | https://github.com/semgrep/semgrep | `semgrep/semgrep:1.188.0` |
| The scan's `sql` part | Dynamic SQL, `xp_cmdshell` and over-broad grants in database code; queries made from joined strings in PHP and Python | This playbook, `tools/security-scan.ps1` | |
| OWASP ZAP | Tests of the app while it runs: passive baseline, active attacks, OpenAPI scan | https://github.com/zaproxy/zaproxy | `ghcr.io/zaproxy/zaproxy:2.17.1` |
| curl | The probe's cookie and error-page checks | https://github.com/curl/curl-container | `curlimages/curl:8.23.0` |
| security-audit skill (Cloudflare) | Deep audit with independent verification | https://github.com/cloudflare/security-audit-skill | commit `c1c8a8c`, pinned in `scripts/install.ps1` |
| `/security-review` | Claude Code's review of the diff | Built into Claude Code | |
| actions/checkout | The CI workflow's checkout | https://github.com/actions/checkout | v7.0.1, pinned by commit |

`tools/security-scan.ps1` and `tools/security-probe.ps1` pin each image by tag **and digest**
(`image:tag@sha256:...`). Thus, if someone moves a tag on the registry, that cannot change what runs.
`scripts/install.ps1` pins the skill. To move one:
1. Read what changed in the new version.
2. Get the new digest: `docker buildx imagetools inspect <image>:<tag>` (the `Digest:` line).
3. Update the tag and the digest in a pull request.
4. Run the scan (or the probe) on two projects.

Some MCP servers help you write code, but they are not security checks: `decisions/mcp-servers.md` (Microsoft Learn,
AWS Knowledge, Azure pricing, the Docker MCP Toolkit). These servers are suggested, but not adopted yet:
- Context7, for current library docs
- Playwright (Microsoft), to check a web page in a headless browser
- the Bicep schemas in the Azure MCP Server

## The four layers

There are four layers, from the cheapest to the deepest. The first layer runs on every change. The second layer tests
the app while it runs. The third layer runs on every pull request. The fourth layer runs before a release.

| Layer | What | When | Who |
|---|---|---|---|
| 1. Scan | `.ai/tools/security-scan.ps1`: secrets (gitleaks), dependencies (osv-scanner), code patterns (semgrep), database code (`sql`) | Before every pull request, and in GitHub Actions on every pull request, every push to `main` and every Monday | Claude Code runs it; CI repeats it |
| 2. Probe | `.ai/tools/security-probe.ps1`: the app while it runs in its local Docker container, through OWASP ZAP and curl | Before every version build, and before a pull request that touches pages, routes, sign-in, sessions or database code | Claude Code runs it |
| 3. Review | Claude Code's security review of the diff, and in projects where `GEMINI.md` says so, Antigravity as security auditor | Every pull request | Claude Code, Antigravity |
| 4. Audit | Cloudflare's `security-audit` skill: a whole-repo audit where a second agent tries to disprove every finding | Before a major release, after large auth or payment changes, about every quarter for a live app | Claude Code, on request |

GitHub Actions is the default. If you run CI on your own machines, run the same scan there
([optional setups](../decisions/optional-setups.md)).

The local model does no part of these layers. It never gets a security fix (`decisions/tool-roles.md`).

## 1. The scan

Start Docker. Then run this command in `pwsh`, from the project folder:

```powershell
pwsh .ai/tools/security-scan.ps1
```

| Part | Tool (pinned) | Fails on | Reported only |
|---|---|---|---|
| `secrets` | gitleaks | Any secret anywhere in git history | |
| `deps` | osv-scanner | A score of 7.0 or more (high, critical) in a package that ships | Lower scores, and dev-only packages |
| `code` | semgrep, `p/default` rules | ERROR findings or an incomplete scan | WARNING and INFO findings in a complete scan |
| `sql` | the script itself (no Docker) | See below | See below |

Exit code 0 means that nothing fails. Exit code 1 means that findings fail. Exit code 2 means that the scan could not
run. `-Only secrets,deps` runs some parts. `-Only sql` runs without Docker.

- The scan writes nothing into the repo. The full reports go to a temp folder, and the summary gives the location. Keep
  the reports private. They describe real weaknesses.
- Data that goes out of the machine: package names and versions (to osv.dev), and the semgrep rule download, with
  metrics off. No source code goes out.

### The `sql` part

The "Stored procedures only" rule prevents SQL that PHP builds. But SQL injection is still possible in a procedure that
builds a string and runs it. This part reads each `.sql`, `.php` and `.py` file that the project tracks (not
`vendor/`, `node_modules/`, `dist/`, `build/` or a virtual environment). It ignores comments in `.sql` files.

| Id | Where | Fails on |
|---|---|---|
| `exec-dynamic` | `.sql` | `EXEC(...)` or `EXECUTE(...)`: runs a string as SQL with no parameters |
| `dynamic-sql-concat` | `.sql` | In a file that runs dynamic SQL, a variable joined into SQL text with `+` (other than the variable being built, `QUOTENAME()`, or a cast to a number or date); `sp_executesql N'...' + @x`; PostgreSQL `EXECUTE ... \|\|` or `format()` with `%s` |
| `xp-cmdshell` | `.sql` | `xp_cmdshell` anywhere |
| `grant-high-privilege` | `.sql` | A login added to `db_owner`, `db_ddladmin`, `db_securityadmin`, `db_accessadmin` or `sysadmin`; `GRANT ALL`, `CONTROL`, `IMPERSONATE`, `ALTER ANY`, `TAKE OWNERSHIP`; PostgreSQL `SUPERUSER` |
| `sql-concat-php` | `.php` | A `sqlsrv_query`, `sqlsrv_prepare`, `odbc_exec`, `odbc_prepare`, `mysqli_query`, `pg_query`, `->query`, `->prepare` or `->exec` call whose SQL text joins in a variable (`.` or `"...$x..."`) |
| `sql-concat-py` | `.py` | `.execute()` or `.executemany()` with an f-string, `%`, `+` or `.format()` |

The scan reports these, but they do not fail. Check them by hand:
- `sp_executesql`: make sure that the code builds the statement only from fixed text and `QUOTENAME()`. Make sure that
  it passes each value as a parameter.
- `prepare-from` (MySQL `PREPARE ... FROM`): do the same check. The values must go through `EXECUTE ... USING`.
- `grant-table`: `GRANT SELECT, INSERT, UPDATE or DELETE ON` a table, or `db_datareader` or `db_datawriter`. If the
  standard is stored procedures only, the app login gets `EXECUTE` and nothing else.

This is the safe form for SQL Server:

```sql
DECLARE @sql NVARCHAR(MAX) = N'SELECT * FROM dbo.people WHERE id = @id ORDER BY ' + QUOTENAME(@col);
EXEC sp_executesql @sql, N'@id INT', @id = @id;
```

The check reads one line at a time. Thus it can miss a string that the code builds across many lines or in another
procedure. The probe (part 2) and the review (part 3) are the backstop.

### Set it up in a project
1. Sync the playbook (`scripts/sync-playbook.ps1`), so that `.ai/tools/security-scan.ps1` is in the project.
2. Copy `.ai/templates/github/security-scan.yml` to `.github/workflows/security-scan.yml`.
3. Run the scan. Fix or accept each finding that fails (below), until the scan passes.
4. Add the scan to `CLAUDE.md`, "This project": the command, and the result with the date.

### When it fails
- **A secret:**
  1. If the secret ever worked, treat it as leaked. Revoke it and issue a new one first.
  2. Then remove it from the code.
  3. A history rewrite does not undo a leak. Thus the revoke step is the important step.
  4. You can accept a value that is public on purpose, such as a key that every browser receives. Say why.
- **A vulnerable package:**
  1. Upgrade it. Then run the tests.
  2. If no fix exists, or if the project never uses the vulnerable code path, accept it. Give that reason and a review
     date of 3 months or less.
- **A code finding:**
  1. Read the code. If the finding is real, write a test that fails, then fix it. Do this in Claude Code or Antigravity.
  2. If it is a false alarm, accept it. Say why.
- **A database code finding:** pass each value as a parameter (`sp_executesql` with a parameter list, `?`
  placeholders in PHP, placeholders in Python). Check each name (for example, a column to sort by) against a fixed
  list. Then wrap the name in `QUOTENAME()`. Give the app login `EXECUTE` only.

### Accepting a finding
Write the finding in `.security-accepted.json` at the project root. Commit the file. The scan and the probe both read
it. Each entry must have every field:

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
  - sql and probe: the id that the summary prints, such as `dynamic-sql-concat` or `cookie-httponly`.
  - zap: the plugin id that the summary prints, such as `10038`.
- `file`: the path as the scan prints it. It is optional for `osv`. For `probe`, the cookie name (cookie checks) or the
  path (error-page checks). For `zap`, do not include it.
- `package`: for `osv`, the package name. Optional.
- `reviewBy`: not more than 6 months in the future, and not more than 3 months for a package. After that date, the
  entry accepts nothing until a person checks it again.
- The scan and the probe give a warning about an entry that matches nothing (fixed, or misspelled). Remove that entry.
- Only the user approves an entry. To propose an entry, an agent writes it with its reason, and with `approvedBy` and
  `approvedOn` empty. The scan accepts nothing from an incomplete entry. Thus the scan continues to fail until the
  user reads the reason and completes the two fields.

## 2. The probe (the running app)

The scan reads code. The probe tests the app while it runs, as an attacker sees it. It tests only a **local Docker
container**. The target must be `localhost`, or a container on the Docker network that you name. The probe refuses all
other targets.

### Run it

1. Start the containers of the app, as for development (`docker compose up -d`). For the `active` and `api` parts, use
   a throwaway database. These parts send junk into every form and operation.
2. Find the address of the app. There are two methods:
   - **By container name (works on every OS, recommended):** `docker network ls` shows the compose network, usually
     `<folder>_default`. The compose service name is the host. For example, service `web` on port 80:

     ```powershell
     pwsh .ai/tools/security-probe.ps1 -Target http://web:80 -Network myapp_default -Paths /login.php,/api/items
     ```
   - **By localhost port** (Windows and macOS with Docker Desktop):

     ```powershell
     pwsh .ai/tools/security-probe.ps1 -Target http://localhost:8080 -Paths /login.php,/api/items
     ```

     On Linux, another container cannot get access to a port published on `127.0.0.1` (as
     `checklists/project-setup.md` asks). Use the container name instead.
3. Read the summary. Exit code 0 means that nothing fails. Exit code 1 means that findings fail. Exit code 2 means that
   the probe could not run (Docker does not run, nothing answers at the address, or the target is not local).

Run it from the project folder, so that it finds `.security-accepted.json`. Or give `-Path <project folder>`.

| Part | What it does | Fails on | Reported only | Time |
|---|---|---|---|---|
| `passive` (default) | ZAP baseline: it crawls the app for `-Minutes` (default 1) and reads every response. It sends no attacks | ZAP alerts of high or medium risk | Low and informational alerts | About 30 seconds plus the crawl |
| `checks` (default) | curl: the home page and each `-Paths` entry, each again with a quote in a parameter, and two pages that do not exist | A cookie without `HttpOnly` or `SameSite` (or `SameSite=None` without `Secure`); a cookie without `Secure` over HTTPS; a database error (`SQLSTATE`, ODBC, SQL Server, PDO, MySQL, psycopg, SQLAlchemy, Oracle) or a stack trace or PHP error in any response | A cookie without `Secure` over plain http | Seconds |
| `active` | ZAP full scan: it crawls, then attacks every page and form (SQL injection, cross-site scripting, path traversal and more) | As `passive` | As `passive` | Minutes to an hour, related to the size of the app |
| `api` | ZAP API scan: it attacks every operation in an OpenAPI file, `-ApiSpec <file>` | As `passive` | As `passive` | Minutes |

- `-Only passive,checks` is the default. If you give `-ApiSpec`, the default also includes `api`. For a release, use
  `-Only active,api,checks`.
- `-ApiSpec`: a local OpenAPI file (for example `api/openapi.yaml`). The probe replaces its `servers` address with the
  target.
- `-Paths`: the pages to check for error leaks, especially pages that take an id or a search (`/item.php?id=1`,
  `/api/items`).
- The reports (ZAP's HTML and JSON, and the logs) go to a temp folder, and the summary gives the location. Keep them
  private, as for the scan.

### Signed-in pages

The crawl sees only what a signed-out visitor sees. To test signed-in pages, sign in as a **test account** in a
browser. Copy its session cookie (or token). Pass it through an environment variable:

```powershell
$env:PROBE_AUTH = 'Cookie: PHPSESSID=<value>'      # or 'Authorization: Bearer <token>'
pwsh .ai/tools/security-probe.ps1 -Target http://web:80 -Network myapp_default -AuthHeaderEnv PROBE_AUTH
Remove-Item Env:PROBE_AUTH
```

The value goes to the containers through the environment and a temp file, never on a command line. The probe deletes
the temp file after the run. Use a test account in the local database. Never use the account of a real person.

### When it fails

- **A database error or stack trace in a page:** the app must log the detail and show a plain error page. PHP: set
  `display_errors=Off` in the `php.ini` of the container. Catch database errors where the query runs. Python: set debug
  mode to off. Then examine why a quote got to the database as SQL (the scan's `sql` part, and the review).
- **A cookie flag:** set the flags where the session starts. PHP: `session.cookie_httponly=1` and
  `session.cookie_samesite=Lax` (or `Strict`). Where the app uses HTTPS, also `session.cookie_secure=1`. For other
  cookies, set the same flags in the options of `setcookie()`. You can accept a cookie that page scripts must read
  (rare). Give the reason.
- **A ZAP alert:** open the HTML report. Find the alert. Read its description and the URLs. The correct place for
  missing headers (Content-Security-Policy, X-Frame-Options or `frame-ancestors`) is the nginx config
  (`core/web-security.md`). If an alert does not apply, you can accept it by its plugin id. Give the reason.

### What the probe cannot find

No scanner knows who can see what. Each project tests **access control** with its own tests, because only the project
knows its roles. For every app with sign-in:

1. Create one test account for each role in the local or test database (never real people).
2. Write tests that sign in as each role. The tests request every protected page and API operation, including the
   records of other users by id (`/invoice.php?id=<someone else's>`). Each request must get the answer that the role
   allows: the page, or 403 or 404.
3. Include changes, not only reads. For example, a lower role posts to an admin form, or a user saves the record of a
   different user.
4. Run them with the project's tests (step 1 of the checklist), in Docker.

## 3. The review

Claude Code runs `/security-review` on the diff of every pull request. If the project's `GEMINI.md` says so,
Antigravity also reviews as security auditor. Record each finding as fixed, won't fix (with the reason) or follow-up.

## 4. The audit (Cloudflare's skill)

`scripts/install.ps1 -SecurityAudit` installs the skill on each machine. `scripts/bootstrap.sh` also runs that
command. The skill goes into `~/.claude/skills/security-audit`, pinned to a reviewed commit.

To run the audit, do these steps in Claude Code, from the project folder:
1. Commit or stash first, so that the audit names one commit.
2. In your request, give the scope and the profile. For example: "Run a full security audit of this repo, quick profile, scoped to sign-in and payments: `<paths>`." Use:
   - `quick` for a first look or one area
   - `standard` for a release
   - `deep` for a live app that handles money or sign-in
3. For a large repo, set a budget, for example "at most 30 agents". Every phase uses agents. A `standard` run on a
   large repo is expensive.
4. One run finds about half of what repeated runs find (the figure from Cloudflare). Run it again after fixes and
   before you call an app clear.

The audit writes its reports to `~/security-audit-skill/<repo>/run-<N>/`, outside the repo:
- Keep them there.
- Never commit them, paste them into a pull request, or send them to the local model.
- `REPORT.md` is the summary.
- `NEEDS-VALIDATION.md` lists the items that the source code alone could not settle. If you run the probe against the
  local container, it can settle some of them.

Each `confirmed` finding becomes a task:
1. Create `.ai/tasks/<id>-<name>.md`.
2. Write a test that fails and shows the problem.
3. Fix it in Claude Code or Antigravity on its own branch.
4. Review it, as for any pull request.

Fix the critical and high findings before the next release.

### Updating the audit skill
`install.ps1` contains the pinned commit. To move it:
1. Read the diff between the pinned commit and the new one in `cloudflare/security-audit-skill`. Look for new network
   calls, new commands, and instructions to send data anywhere.
2. Change `$AuditSkillCommit` in a pull request that says what changed.
3. Run `install.ps1 -SecurityAudit` on each machine.
