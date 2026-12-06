# check-standard and check-host

Two read-only checkers for Org A and Org B projects (`standards/README.md`, "Check before release"). Neither changes
a file. Both print one line per check (PASS, WARN, FAIL or SKIP), a plain-language reason and the file to look at, and
exit with code 0 only when nothing FAILs. `check-standard` also shows ACCEPTED for a FAIL or WARN that an approved
exception file covers (see "Exception files" below). A third script, `retrofit-plan.ps1`, turns a `check-standard` run
into a plan for moving an existing app onto the standard (`checklists/retrofit.md`).

| Script | Runs on | Checks |
|---|---|---|
| `scripts/check-standard.ps1` | The dev machine (PowerShell 7 `pwsh` on Windows, macOS or Linux), against a project folder | The project: profile, docs, versions, secrets, UI, SQL, PHP version, desktop permissions |
| `scripts/check-host.sh` | Each server (Ubuntu 24.04 or Oracle Linux 9), by a person | The host: OS, SELinux or AppArmor, `nginx -t`, PHP, TLS expiry, `pdo_sqlsrv`, secrets file modes, purge timer |

Both read their rules from `standards/versions.json`. The quarterly version review updates that file (see
`standards/README.md`, "Quarterly version review"); the newest PHP release in it must be confirmed every quarter.

## check-standard.ps1

Works from any folder:

```powershell
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/my-project            # before a release
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/my-project -Template  # a template repository
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/my-project -Json      # for tools (the playbook MCP server, mcp/)
```

Run these in `pwsh`. From bash or zsh, or if PowerShell refuses to run scripts, use `pwsh -ExecutionPolicy Bypass -File ~/github/ai-playbook/scripts/check-standard.ps1 -Target ...`.

- `-Template`: the profile's REPLACE rows become WARN instead of FAIL. Use it for the template repositories only.
- `-Json`: prints one JSON object: `result`, `counts` (`PASS`, `WARN`, `FAIL`, `SKIP`, `ACCEPTED`), `checks` (each with
  `id`, `status`, `message`, `file`; an ACCEPTED check also has `originalStatus`, `exception`, `kind`, `until`,
  `reviewBy`) and `exceptions` (each exception file read: `file`, `checks`, `kind`, `until`, `approvedBy`, `approvedOn`,
  `reviewBy`, `state` = `valid` / `invalid` / `expired`, `problem`). Fields are only ever added, never renamed.
- Which checks apply comes from `.ai/decisions/project-profile.md`: organization, shape, who uses it, protected or
  public, UI kit. When an answer is missing, the stricter reading is used (students use it; it is protected).
- In a git repository, the "tracked" checks use git. Content checks read tracked files plus untracked files that are not
  ignored. `node_modules`, `vendor`, `target`, `dist` and the synced `.ai/` copy of the playbook are skipped.

### The checks

| Id | FAILs when | Applies to |
|---|---|---|
| `profile.exists` | No `.ai/decisions/project-profile.md`, or it has no question table | All |
| `profile.placeholder` | A row's answer says REPLACE, `YYYY-MM-DD`, is still the template's option list, or a required row is empty (WARN with `-Template`) | All |
| `profile.org` | The owner is not exactly one of Org A, Org B or Personal. Personal runs the general checks only | All |
| `profile.shape` | The shape is not Desktop, Web, or Web and desktop; or it is non-default (Org A: Web only; Org B: anything with a desktop app) and the Exceptions row does not link a decision file that exists | All |
| `playbook.synced` | No `.ai/standards/README.md` | All |
| `playbook.version` | No `.ai/PLAYBOOK_VERSION` (WARN when it is older than the playbook) | All |
| `version.agree` | `tauri.conf.json`, `Cargo.toml` (`[package]`, `[workspace.package]`), `package.json` and the profile's Version row disagree | All |
| `version.release-notes` | `docs/RELEASE-NOTES.md` has no `## x.y.z` heading for the version | All |
| `docs.tracking` | Any of `CLAUDE.md`, `GEMINI.md`, `docs/CLAUDE-RESUME.txt`, `SESSION.md`, `CURRENT-STATUS.md`, `CHANGELOG.md`, `RELEASE-NOTES.md`, `VERSIONING.md`, `DATA-INVENTORY.md` is missing | All |
| `docs.claude-gemini` | (WARN only) Project Overview, Tech Stack or Conventions differ between `CLAUDE.md` and `GEMINI.md` | All |
| `docs.data-inventory` | (WARN only) The data inventory never says how long data is kept | All |
| `secrets.env-tracked` | A `.env` or `.env.*` file (other than `.env.example`) is tracked by git | Git repos |
| `secrets.gitignore` | `.gitignore` is missing or does not ignore `.env` and `.env.*` | All |
| `secrets.private-keys` | A `-----BEGIN ... PRIVATE KEY-----` block, or a `.pfx`, `.p12`, `.key` file, is in the repository (`secrets.pem` WARNs on certificates) | All |
| `secrets.thumbprints` | A 40-hex value next to "thumbprint", "cert", "sign" or "sha1" (WARN for other 40-hex values; allow-list in `versions.json`). A line marked `public-pin` in a comment is a deliberate public verification pin: allowed, and listed in the PASS line | All |
| `secrets.trust-cert` | `TrustServerCertificate=yes` (or `dev_trust_server_certificate = 1`) in a file not marked local-dev (a `dev/` folder, a `.dev.` or `DEV-ONLY` name, or "LOCAL DEVELOPMENT ONLY" in its first lines) | All |
| `secrets.encrypt` | A connection string says `Encrypt=no` | All |
| `identity.secrets` | A client or cookie secret (`client_secret`, `cookie_secret`, `OAUTH2_PROXY_*`, `AZURE_CLIENT_SECRET`, `KANIDM_*`) has a real-looking value | All |
| `identity.config` | A sign-in provider address (Entra tenant URL, Kanidm `/oauth2/openid/` URL) is typed into PHP, TS or Rust code | Org A, protected |
| `orgb.no-own-signin` | `ldap_bind`, `ldap_connect` or a SAML toolkit appears in app code | Org B |
| `orgb.no-kanidm` | Kanidm appears in code or config | Org B |
| `orgb.no-login-page` | (WARN only) A `login.php` or similar page exists | Org B |
| `orgb.deny-cep` | No PHP code mentions `restricted_user` | Org B, protected |
| `orgb.person_id` | (WARN only) No PHP code uses `person_id` | Org B, protected |
| `tabler.assets` | The UI kit is Tabler but no `tabler.min.css` is in the project | Tabler projects |
| `tabler.version` | (WARN only) The Tabler files' version differs from the profile or `versions.json` | Tabler projects |
| `assets.no-cdn` | `cdn.jsdelivr.net`, `unpkg.com`, `cdnjs.cloudflare.com` or a `tabler.io` URL in a served HTML, PHP, TS(X), JS or CSS file | All |
| `colours.primary` | A `theme-primary` value in code, config or SQL is a removed colour (azure, orange, yellow, lime, green, teal, cyan) | All |
| `fonts.students` | `fonts.googleapis.com` or `fonts.gstatic.com` is referenced and students use the app | Org A |
| `sql.php-procs-only` | A PHP string builds `SELECT ... FROM`, `INSERT INTO`, `UPDATE ... SET`, `DELETE FROM`, `MERGE ... USING` or `TRUNCATE TABLE` | Projects with PHP |
| `sql.migrations` | A migration has `CREATE TABLE` without `IF OBJECT_ID ... IS NULL` (or `IF NOT EXISTS`), or `CREATE PROCEDURE/FUNCTION/VIEW/TRIGGER` without `OR ALTER` (WARN for an unguarded `ALTER TABLE ... ADD`) | Projects with SQL |
| `sql.tests` | No `.sql` file with "test" in its name that contains `ROLLBACK` | Projects with SQL |
| `sql.purge` | (WARN only) No purge procedure, or no `.timer` or cron file that schedules it | Projects with SQL |
| `php.version` | A PHP version named in the profile, a Dockerfile, a compose file, `composer.json`, or a deploy script or config (`php8.x-fpm`, `/etc/php/8.x/`, `PHPV=8.x`) is below the minimum or more than two minors behind the newest release (WARN if an exception decision mentions PHP) | Projects naming PHP |
| `desktop.permissions` | (WARN only) A Tauri capability permission is not a default in `versions.json` and no file in `.ai/decisions/` names it | Desktop |
| `desktop.signing` | (WARN only) No `scripts/sign-file.ps1`, no timestamp server in it, or its certificate thumbprint is still a placeholder | Desktop |
| `pinned.versions` | (WARN only) React, TypeScript, Vite, Prettier, Tauri, Rust edition, Prettier printWidth or Node differ from `versions.json` | Where present |
| `placeholders.code` | (WARN only) `REPLACE` is left in code or config (deploy `.example` files and `docs/` are skipped) | All |
| `exceptions.invalid` | (WARN only) An exception file has a missing or malformed header line; it accepts nothing | Projects with exception files |
| `exceptions.expired` | (WARN only) An exception file's Review by date has passed; it accepts nothing | Projects with exception files |
| `exceptions.unused` | (WARN only) An exception file lists a check id that has nothing failing or warning (fixed, misspelled, or already listed in another file) | Projects with exception files |
| `manual.*` | Always SKIP: release-checklist items a script cannot see (second-tool review, test site or first ring first, SQL login tests, host checks, Intune ring, backups, student screens, Org B roles) | Per profile |

### Reference folders

Some folders hold material kept for reference rather than live code: a schema export of a database, a vendor's
sample, an old copy kept for comparison. Code checks (migrations, stored procedures, placeholders, Tabler, colours,
fonts and the rest) skip them; **secret scans still read them**, because a reference copy can still leak a key.

List them in the project's `.ai/reference-paths.txt`, one folder per line, relative to the project root (`#` starts a
comment), or pass them for one run without changing the project:

```
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/old-app -Reference db/schema-export
```

`-Reference` takes several folders (`-Reference a,b`) and adds to the file. The run shows one `PASS reference.paths`
line with the folders and how many files they hold; an entry that doesn't exist, points outside the project, or uses
wildcards gives `WARN reference.paths` and is ignored. `retrofit-plan.ps1` and the MCP tools accept the same option.

Other false alarms the checks avoid:
- SQL's own `REPLACE(...)` function and `RESTORE ... WITH REPLACE` are not counted as placeholders.
- SQLite schema files (they mention `PRAGMA` or SQLite) are not judged as SQL Server migrations.
- `ALTER TABLE ... ADD CONSTRAINT` is not flagged; a column add counts as guarded when an `IF NOT EXISTS` or
  `COL_LENGTH` check appears earlier in the same batch (since the last `GO`).

### Exception files

An approved departure from the standard (`standards/README.md`, "Exceptions") that `check-standard` reports is written
as one file per exception, `.ai/decisions/exception-<short-name>.md`, copied from `templates/exception.md`. Before the
first `## ` heading it has these lines (a leading `- ` or `**bold**` key is fine; lines inside `<!-- -->` are ignored):

```text
Check: php.version, sql.migrations
Kind: later
Until: the move to Azure
Approved by: A. Owner, 2026-11-22
Review by: 2027-05-31
```

- `Check`: one or more check ids exactly as `check-standard` prints them, comma-separated. `exceptions.*` ids can't be
  accepted.
- `Kind`: `accepted` (a permanent, deliberate difference) or `later` (fixed at a named event). `Until` is required for
  `later`.
- `Approved by`: a name, a comma, and the approval date (`YYYY-MM-DD`, not in the future).
- `Review by`: a `YYYY-MM-DD` date. On the day itself the exception still counts; from the next day it has expired. It may be at most one year after the approval date (2026-11-22); a later date makes the file invalid.
- Each key appears once. A file that is a link (symbolic link or junction), is over 64 KB, or sits in a linked `.ai` or
  `.ai/decisions` folder is not trusted and accepts nothing.

A **valid** file (all of the above present and well formed, review date not passed) turns every FAIL or WARN with a
listed id into ACCEPTED. The text output adds the original status, the kind, `Until`, the file and the review date to
the line; the JSON adds `originalStatus`, `exception`, `kind`, `until` and `reviewBy`. ACCEPTED never fails the run, and
the summary line counts it (`Result: PASS (20 pass, 0 warn, 0 fail, 6 skip, 2 accepted)`).

An **invalid** or **expired** file hides nothing: the original FAIL or WARN stays, and `exceptions.invalid` or
`exceptions.expired` names the file and why. A listed id with nothing failing gives `exceptions.unused`. The older
links still work as before: a non-default shape needs an exception file linked from the profile's Exceptions row
(`profile.shape`), and a linked decision that mentions PHP turns a `php.version` FAIL into WARN.

## retrofit-plan.ps1

Makes the plan for step 3 of `checklists/retrofit.md`. Works from any folder:

```powershell
~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target ~/github/my-project                         # writes .ai/decisions/retrofit-plan.md
~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target ~/github/my-project -OutFile ~/plan.md       # writes it elsewhere
~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target ~/github/my-project -Stdout                  # prints it, writes nothing
```

- It runs `check-standard.ps1 -Json` (add `-Template` for a template repository) and writes a Markdown plan: a header
  (project, date, playbook version, counts), one table row per FAIL, WARN and ACCEPTED line (priority, status, check id,
  what was found, the rule in the standard, a suggested action, and an empty **Decision** column for the owner:
  `fix` / `accept` / `later: <event>`; ACCEPTED rows show their existing decision), then "Next steps".
- Priority order: 1 security and secrets, 2 student or personal data, 3 sign-in and roles, 4 servers and versions,
  5 database conventions, 6 UI and appearance, 7 docs and profile. The check-id-to-rule map is at the top of the script;
  a new check falls back to its area, or to "see standards/README.md". Add a row there when you add a check.
- Read-only on the project, except the plan file. It refuses to overwrite an existing plan (it may hold the owner's
  decisions) unless `-Force` is given; exit code 2 means it refused. `-Stdout` cannot be combined with `-OutFile`.
- The retrofit plan quotes `check-standard`'s messages, so `check-standard` never treats `retrofit-plan.md` as a written
  reason for a Tauri permission.

## Tests

From any folder, in `pwsh`: `~/github/ai-playbook/scripts/tests/run-tests.ps1 -Templates`. The suite passes on
Windows, macOS and Linux.
It copies `scripts/tests/fixtures/base` (a fake project with three known FAILs) to the system temp folder once per case, adds the
case's exception files from `scripts/tests/fixtures/exceptions/` (valid, expired, malformed, unused, later), and checks
the text and JSON output, the exit code and `retrofit-plan.ps1`. `-Templates` also runs both template repositories with
`-Template` and expects 0 FAIL and 0 ACCEPTED. Nothing outside the temp folder is written. The template
repositories are looked for at `~/github/orga-desktop-template` and `~/github/orga-web-desktop-template`.

## check-host.sh

Copy `check-host.sh` and `standards/versions.json` to the server (for example your home folder), then run from that
folder:

```bash
cd ~
sudo bash check-host.sh --versions versions.json --host app.example.org --host admin.example.org \
    --secrets /etc/my-app --web-root /var/www/my-app
```

- `--versions` gives the PHP minimum and newest release; `--newest-php 8.5` works instead.
- `--org orga|orgb` overrides the organization guessed from the OS.
- `--host` checks the TLS certificate of each public name (WARN under 21 days, change with `--warn-days`).
- `--secrets` lists secrets files or folders; each file must be mode 600 or 640 (400 and 440 also pass). Only the mode
  and owner are read, never the contents.
- Web roots come from `--web-root`, nginx `root` lines and `/var/www`; a `.env` in any of them FAILs.
- Without sudo, `nginx -t` and the AppArmor profile count say WARN or PASS with a note instead of guessing. Inside a
  container, the kernel checks (SELinux, AppArmor) and systemd timers say SKIP.

| Id | FAILs when |
|---|---|
| `os.version` | Not Ubuntu 24.04 (Org A) or Oracle Linux 9 (Org B) |
| `mac.enforcing` | SELinux is not Enforcing (Oracle Linux); AppArmor is off or enforces nothing (Ubuntu) |
| `nginx.test` | `nginx -t` fails (SKIP when nginx is not installed) |
| `php.version`, `php.fpm` | The CLI or an installed PHP-FPM breaks the version rule |
| `php.pdo_sqlsrv` | `pdo_sqlsrv` is not loaded in the PHP CLI |
| `tls.expiry` | A certificate has expired or cannot be fetched (WARN when it expires soon) |
| `secrets.modes` | A secrets file is readable by everyone (WARN for other unusual modes) |
| `secrets.webroot` | A `.env` file sits inside a web root |
| `purge.timer` | No systemd timer or cron job with "purge" in it |
| `docker.absent` | (WARN only) Docker or containerd is installed on the server |

## Adding a check

1. Find the rule in `standards/*.md`. A check enforces a written rule; if the rule isn't written, write it first (pull
   request, the owner told).
2. Add a block to `check-standard.ps1` in the matching section (profile, docs, secrets, identity, UI, SQL, PHP,
   desktop). Use the helpers: `$ProjFiles`, `$CodeFiles`, `$ServedFiles`, `$PhpFiles`, `$SqlFiles` for the file sets,
   `Find-InFiles <files> <regex> [-SkipCommentLines]` to search (wrap the result in `@()`), and
   `Add-Check '<area.name>' PASS|WARN|FAIL|SKIP '<plain reason>' '<file>'` to report. Use `$Org`, `$Shape`, `$Students`,
   `$Protected` and `$TablerKit` to decide whether it applies, and SKIP with a reason when it doesn't.
3. Anything that changes by quarter (a version, a list of allowed values) goes in `standards/versions.json`, not in the
   script.
4. FAIL only for a rule the standard states as a must. Use WARN for things that need a person's judgement.
5. Test: build a throwaway project outside the repositories that breaks the rule and show it FAILs for the right
   reason; run both template repositories with `-Template` and show nothing new FAILs; parse-check the script
   (`[System.Management.Automation.Language.Parser]::ParseFile`). For `check-host.sh`: `bash -n`, then a run in a
   Docker `ubuntu:24.04` container.
6. In an organization playbook, put the organization's own checks in `org/checks.ps1` instead (ids start with the
   organization id), their fixes in `org/retrofit.json`, and server checks in `org/check-host-org.sh`. Never edit
   this script there: change it in the base playbook (`templates/org/README.md`).
7. Add the check to the tables above and, if it replaces a by-hand item, to `checklists/release.md`. Give it a row
   (priority, rule, suggested action) in the map at the top of `retrofit-plan.ps1`, and run `scripts/tests/run-tests.ps1`.

## Limits

These are text searches, not parsers. They catch the common mistakes, not a determined workaround: a raw query built
from many small strings, a CDN address put together at run time, or a colour set under a different key will get past.
A PASS means "nothing found", not "proven safe". Code review stays the main gate.
