# check-standard and check-host

This file describes two read-only checkers for Org A and Org B projects (`standards/README.md`, "Check before
release"). The checkers do not change files. Both print one line for each check (PASS, WARN, FAIL or SKIP), a
plain-language reason and the file to examine. Both exit with code 0 only when no check FAILs.

For a FAIL or WARN that an approved exception file covers, `check-standard` also shows ACCEPTED (see "Exception files"
below). A third script, `retrofit-plan.ps1`, uses a `check-standard` run to make a plan. The plan moves an existing app
onto the standard (`checklists/retrofit.md`).

| Script | Runs on | Checks |
|---|---|---|
| `scripts/check-standard.ps1` | The dev machine (PowerShell 7 `pwsh` on Windows, macOS or Linux), against a project folder | The project: profile, docs, versions, secrets, UI, SQL, PHP version, desktop permissions |
| `scripts/check-host.sh` | Each server (Ubuntu 24.04 or Oracle Linux 9). A person runs it | The host: OS, SELinux or AppArmor, `nginx -t`, PHP, TLS expiry, `pdo_sqlsrv`, secrets file modes, purge timer |

Both checkers read their rules from `standards/versions.json`. The quarterly version review updates that file (see
`standards/README.md`, "Quarterly version review"). Every quarter, confirm the newest PHP release in that file.

## check-standard.ps1

These commands work from any folder:

```powershell
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/my-project            # before a release
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/my-project -Template  # a template repository
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/my-project -Json      # for tools (the playbook MCP server, mcp/)
```

Run these commands in `pwsh`. If you use bash or zsh, or if PowerShell refuses to run scripts, use `pwsh -ExecutionPolicy Bypass -File ~/github/ai-playbook/scripts/check-standard.ps1 -Target ...`.

- `-Template`: the REPLACE rows of the profile become WARN, not FAIL. Use it only for the template repositories.
- `-Json`: prints one JSON object: `result`, `counts` (`PASS`, `WARN`, `FAIL`, `SKIP`, `ACCEPTED`), `checks` (each with
  `id`, `status`, `message`, `file`; an ACCEPTED check also has `originalStatus`, `exception`, `kind`, `until`,
  `reviewBy`) and `exceptions` (each exception file read: `file`, `checks`, `kind`, `until`, `approvedBy`, `approvedOn`,
  `reviewBy`, `state` = `valid` / `invalid` / `expired`, `problem`). New versions only add fields. They never rename
  fields.
- `.ai/decisions/project-profile.md` sets which checks apply: organization, shape, who uses it, protected or public,
  UI kit. When an answer is missing, the checks use the stricter reading (students use it; it is protected).
- In a git repository, the "tracked" checks use git. Content checks read tracked files, plus untracked files that git
  does not ignore. The checks skip `node_modules`, `vendor`, `target`, `dist` and the synced `.ai/` copy of the
  playbook.

### The checks

| Id | FAILs when | Applies to |
|---|---|---|
| `profile.exists` | No `.ai/decisions/project-profile.md`, or it has no question table | All |
| `profile.placeholder` | The answer in a row says REPLACE or `YYYY-MM-DD`, or is still the option list of the template. Or a required row is empty (WARN with `-Template`) | All |
| `profile.org` | The owner is not exactly one of Org A, Org B or Personal. For Personal, only the general checks run | All |
| `profile.shape` | The shape is not Desktop, Web, or Web and desktop. Or the shape needs an exception (Org A: Web only. Org B: a shape with a desktop app), and the Exceptions row does not link a decision file that exists | All |
| `playbook.synced` | No `.ai/standards/README.md` | All |
| `playbook.version` | No `.ai/PLAYBOOK_VERSION` (WARN when it is older than the playbook) | All |
| `version.agree` | `tauri.conf.json`, `Cargo.toml` (`[package]`, `[workspace.package]`), `package.json` and the Version row of the profile do not agree | All |
| `version.release-notes` | `docs/RELEASE-NOTES.md` has no `## x.y.z` heading for the version | All |
| `docs.tracking` | One of `CLAUDE.md`, `GEMINI.md`, `docs/CLAUDE-RESUME.txt`, `SESSION.md`, `CURRENT-STATUS.md`, `CHANGELOG.md`, `RELEASE-NOTES.md`, `VERSIONING.md`, `DATA-INVENTORY.md` is missing | All |
| `docs.claude-gemini` | (WARN only) Project Overview, Tech Stack or Conventions are different in `CLAUDE.md` and `GEMINI.md` | All |
| `docs.data-inventory` | (WARN only) The data inventory never says how long to keep data | All |
| `secrets.env-tracked` | Git tracks a `.env` or `.env.*` file (other than `.env.example`) | Git repos |
| `secrets.gitignore` | `.gitignore` is missing or does not ignore `.env` and `.env.*` | All |
| `secrets.private-keys` | The repository has a `-----BEGIN ... PRIVATE KEY-----` block, or a `.pfx`, `.p12` or `.key` file (`secrets.pem` WARNs on certificates) | All |
| `secrets.thumbprints` | A 40-hex value is next to "thumbprint", "cert", "sign" or "sha1" (WARN for other 40-hex values; allow-list in `versions.json`). A line with `public-pin` in a comment is a deliberate public verification pin. The check allows it and lists it in the PASS line | All |
| `secrets.trust-cert` | `TrustServerCertificate=yes` (or `dev_trust_server_certificate = 1`) is in a file without a local-dev mark (a `dev/` folder, a `.dev.` or `DEV-ONLY` name, or "LOCAL DEVELOPMENT ONLY" in its first lines) | All |
| `secrets.encrypt` | A connection string says `Encrypt=no` | All |
| `identity.secrets` | A client or cookie secret (`client_secret`, `cookie_secret`, `OAUTH2_PROXY_*`, `AZURE_CLIENT_SECRET`, `KANIDM_*`) has a real-looking value | All |
| `identity.config` | PHP, TS or Rust code contains a sign-in provider address (Entra tenant URL, Kanidm `/oauth2/openid/` URL) | Org A, protected |
| `orgb.no-own-signin` | `ldap_bind`, `ldap_connect` or a SAML toolkit is in app code | Org B |
| `orgb.no-kanidm` | Kanidm is in code or config | Org B |
| `orgb.no-login-page` | (WARN only) A `login.php` or similar page exists | Org B |
| `orgb.deny-cep` | No PHP code mentions `restricted_user` | Org B, protected |
| `orgb.person_id` | (WARN only) No PHP code uses `person_id` | Org B, protected |
| `tabler.assets` | The UI kit is Tabler, but the project has no `tabler.min.css` | Tabler projects |
| `tabler.version` | (WARN only) The version of the Tabler files is different from the profile or `versions.json` | Tabler projects |
| `assets.no-cdn` | A served HTML, PHP, TS(X), JS or CSS file contains `cdn.jsdelivr.net`, `unpkg.com`, `cdnjs.cloudflare.com` or a `tabler.io` URL | All |
| `colours.primary` | A `theme-primary` value in code, config or SQL is a removed colour (azure, orange, yellow, lime, green, teal, cyan) | All |
| `fonts.students` | The project refers to `fonts.googleapis.com` or `fonts.gstatic.com`, and students use the app | Org A |
| `sql.php-procs-only` | A PHP string builds `SELECT ... FROM`, `INSERT INTO`, `UPDATE ... SET`, `DELETE FROM`, `MERGE ... USING` or `TRUNCATE TABLE` | Projects with PHP, in a SQL Server organization |
| `sql.php-prepared` | A PHP line builds SQL from a variable (`"... WHERE id = $id"` or `'SELECT ...' . $x`), or calls `pg_query`. `$1` parameters are correct | Projects with PHP, in a PostgreSQL organization (`"database": "postgresql"` in `org.json`) |
| `sql.migrations` | A migration has `CREATE TABLE` without `IF OBJECT_ID ... IS NULL` (or `IF NOT EXISTS`), or `CREATE PROCEDURE/FUNCTION/VIEW/TRIGGER` without `OR ALTER` (PostgreSQL: `OR REPLACE`) (WARN for an unguarded `ALTER TABLE ... ADD`) | Projects with SQL |
| `sql.tests` | No `.sql` file has "test" in its name and contains `ROLLBACK` | Projects with SQL |
| `sql.purge` | (WARN only) No purge procedure, or no `.timer` or cron file that schedules it | Projects with SQL |
| `php.version` | The profile, a Dockerfile, a compose file, `composer.json`, or a deploy script or config (`php8.x-fpm`, `/etc/php/8.x/`, `PHPV=8.x`) names a PHP version. That version is below the minimum, or more than two minors behind the newest release (WARN if an exception decision mentions PHP) | Projects naming PHP. A web app with no PHP version named gets a WARN. If the profile says PHP version None and the project has no PHP file, the check is skipped |
| `desktop.permissions` | (WARN only) A Tauri capability permission is not a default in `versions.json`, and no file in `.ai/decisions/` names it | Desktop |
| `desktop.signing` | (WARN only) No `scripts/sign-file.ps1`, no timestamp server in it, or its certificate thumbprint is still a placeholder | Desktop |
| `pinned.versions` | (WARN only) React, TypeScript, Vite, Prettier, Tauri, Rust edition, Prettier printWidth or Node are different from `versions.json` | Where present |
| `placeholders.code` | (WARN only) `REPLACE` stays in code or config (the check skips deploy `.example` files and `docs/`) | All |
| `exceptions.invalid` | (WARN only) An exception file has a missing or malformed header line. That file accepts nothing | Projects with exception files |
| `exceptions.expired` | (WARN only) The Review by date of an exception file has passed. That file accepts nothing | Projects with exception files |
| `exceptions.unused` | (WARN only) An exception file lists a check id that has no FAIL or WARN (fixed, misspelled, or already listed in another file) | Projects with exception files |
| `manual.*` | Always SKIP: release-checklist items that a script cannot see (second-tool review, test site or first ring first, SQL login tests, host checks, Intune ring, backups, student screens, Org B roles) | Per profile |

### Reference folders

Some folders hold material that you keep for reference, not live code: a schema export of a database, a sample from a
vendor, an old copy for comparison. Code checks (migrations, stored procedures, placeholders, Tabler, colours, fonts
and the rest) skip them, but **secret scans still read them**, because a reference copy can still leak a key.

List these folders in the `.ai/reference-paths.txt` file of the project. Write one folder on each line, relative to the
project root (`#` starts a comment). Or, to use them for one run with no change to the project, give them on the
command line:

```
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/old-app -Reference db/schema-export
```

`-Reference` takes more than one folder (`-Reference a,b`) and adds them to the folders in the file. The run shows one
`PASS reference.paths` line with the folders and the number of files in them. If an entry does not exist, points
outside the project, or uses wildcards, the run shows `WARN reference.paths` and ignores the entry.
`retrofit-plan.ps1` and the MCP tools accept the same option.

The checks also prevent these false alarms:
- SQL's own `REPLACE(...)` function and `RESTORE ... WITH REPLACE` do not count as placeholders.
- SQLite schema files (they mention `PRAGMA` or SQLite) do not get the SQL Server migration checks.
- The checks do not flag `ALTER TABLE ... ADD CONSTRAINT`. A column add counts as guarded when an `IF NOT EXISTS` or
  `COL_LENGTH` check occurs earlier in the same batch (after the last `GO`).

### Exception files

Write each approved departure from the standard (`standards/README.md`, "Exceptions") that `check-standard` reports
as one file for each exception: `.ai/decisions/exception-<short-name>.md`. Copy this file from
`templates/exception.md`. Before the first `## ` heading, the file has these lines. A leading `- ` or `**bold**` key
is fine. The checker ignores lines inside `<!-- -->`.

```text
Check: php.version, sql.migrations
Kind: later
Until: the move to Azure
Approved by: A. Owner, 2026-11-22
Review by: 2027-05-31
```

- `Check`: one or more check ids, exactly as `check-standard` prints them, with commas between them. An exception
  file cannot accept `exceptions.*` ids.
- `Kind`: `accepted` (a permanent, deliberate difference) or `later` (fixed at a named event). `Until` is required for
  `later`.
- `Approved by`: a name, a comma, and the approval date (`YYYY-MM-DD`, not in the future).
- `Review by`: a `YYYY-MM-DD` date. On that day, the exception still counts. From the next day, it has expired. The date must be no more than one year after the approval date (2026-11-22). A later date makes the file invalid.
- Each key occurs one time. The checker does not trust a file that is a link (symbolic link or junction) or is over
  64 KB. It also does not trust a file in a linked `.ai` or `.ai/decisions` folder. A file that is not trusted accepts
  nothing.

A **valid** file has all of the above lines in the correct form, and its review date has not passed. It changes every
FAIL or WARN with a listed id into ACCEPTED. The text output adds the original status, the kind, `Until`, the file and
the review date to the line. The JSON adds `originalStatus`, `exception`, `kind`, `until` and `reviewBy`. ACCEPTED
never fails the run. The summary line counts it (`Result: PASS (20 pass, 0 warn, 0 fail, 6 skip, 2 accepted)`).

An **invalid** or **expired** file hides nothing: the original FAIL or WARN stays. `exceptions.invalid` or
`exceptions.expired` names the file and the reason. If a listed id has nothing that fails, the run gives
`exceptions.unused`. The older links still work as before. A non-default shape needs an exception file that the
Exceptions row of the profile links to (`profile.shape`). A linked decision that mentions PHP changes a `php.version`
FAIL into WARN.

## retrofit-plan.ps1

This script makes the plan for step 3 of `checklists/retrofit.md`. It works from any folder:

```powershell
~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target ~/github/my-project                         # writes .ai/decisions/retrofit-plan.md
~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target ~/github/my-project -OutFile ~/plan.md       # writes it elsewhere
~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target ~/github/my-project -Stdout                  # prints it, writes nothing
```

- It runs `check-standard.ps1 -Json`. For a template repository, add `-Template`. Then it writes a Markdown plan: a
  header (project, date, playbook version, counts), one table row for each FAIL, WARN and ACCEPTED line, then "Next
  steps". Each row has the priority, status, check id, what the check found, the rule in the standard, a suggested
  action, and an empty **Decision** column for the owner: `fix` / `accept` / `later: <event>`. ACCEPTED rows show
  their existing decision.
- Priority order: 1 security and secrets, 2 student or personal data, 3 sign-in and roles, 4 servers and versions,
  5 database conventions, 6 UI and appearance, 7 docs and profile. The map from check id to rule is at the top of the
  script. If a new check has no row in the map, the script uses its area, or "see standards/README.md". When you add a
  check, add a row there.
- It is read-only on the project, except for the plan file. It refuses to overwrite an existing plan (the plan can
  hold the decisions of the owner), unless you give `-Force`. Exit code 2 means that it refused. You cannot use
  `-Stdout` together with `-OutFile`.
- The retrofit plan quotes the messages of `check-standard`. Thus `check-standard` never treats `retrofit-plan.md` as a
  written reason for a Tauri permission.

## Tests

Run this from any folder, in `pwsh`: `~/github/ai-playbook/scripts/tests/run-tests.ps1 -Templates`. The suite passes
on Windows, macOS and Linux.

For each case, the suite copies `scripts/tests/fixtures/base` (a fake project with three known FAILs) to the system temp
folder one time. It adds the exception files of the case from `scripts/tests/fixtures/exceptions/` (valid, expired,
malformed, unused, later). Then it checks the text and JSON output, the exit code and `retrofit-plan.ps1`. `-Templates`
also runs both template repositories with `-Template`, and expects 0 FAIL and 0 ACCEPTED. The suite writes nothing
outside the temp folder. It looks for the template repositories at `~/github/orga-desktop-template` and
`~/github/orga-web-desktop-template`.

## check-host.sh

Copy `check-host.sh` and `standards/versions.json` to the server (for example, to your home folder). Then run the
script from that folder:

```bash
cd ~
sudo bash check-host.sh --versions versions.json --host app.example.org --host admin.example.org \
    --secrets /etc/my-app --web-root /var/www/my-app
```

- `--versions` gives the PHP minimum and newest release. You can use `--newest-php 8.5` instead.
- `--org orga|orgb` overrides the organization that the script guesses from the OS.
- `--host` checks the TLS certificate of each public name (WARN under 21 days; change this limit with `--warn-days`).
- `--secrets` lists secrets files or folders. Each file must have mode 600 or 640 (400 and 440 also pass). The script
  reads only the mode and owner, never the contents.
- The script gets web roots from `--web-root`, nginx `root` lines and `/var/www`. A `.env` in any of them FAILs.
- Without sudo, `nginx -t` and the AppArmor profile count say WARN or PASS with a note, and do not guess. In a
  container, the kernel checks (SELinux, AppArmor) and systemd timers say SKIP.

| Id | FAILs when |
|---|---|
| `os.version` | Not Ubuntu 24.04 (Org A) or Oracle Linux 9 (Org B) |
| `mac.enforcing` | SELinux is not Enforcing (Oracle Linux); AppArmor is off or enforces nothing (Ubuntu) |
| `nginx.test` | `nginx -t` fails (SKIP when nginx is not installed) |
| `php.version`, `php.fpm` | The CLI or an installed PHP-FPM breaks the version rule |
| `php.pdo_sqlsrv` | The PHP CLI does not load `pdo_sqlsrv` |
| `tls.expiry` | A certificate has expired, or the script cannot get it (WARN when it expires soon) |
| `secrets.modes` | All users can read a secrets file (WARN for other unusual modes) |
| `secrets.webroot` | A `.env` file is in a web root |
| `purge.timer` | No systemd timer or cron job has "purge" in it |
| `docker.absent` | (WARN only) Docker or containerd is installed on the server |

## Adding a check

1. Find the rule in `standards/*.md`. A check enforces a written rule. If the rule is not written, write it first.
   Make the change in a pull request, and tell the owner.
2. Add a block to `check-standard.ps1` in the correct section (profile, docs, secrets, identity, UI, SQL, PHP,
   desktop). Use the helpers: `$ProjFiles`, `$CodeFiles`, `$ServedFiles`, `$PhpFiles`, `$SqlFiles` for the file sets,
   `Find-InFiles <files> <regex> [-SkipCommentLines]` to search (put the result inside `@()`), and
   `Add-Check '<area.name>' PASS|WARN|FAIL|SKIP '<plain reason>' '<file>'` to report. Use `$Org`, `$Shape`, `$Students`,
   `$Protected` and `$TablerKit` to decide if the check applies. If it does not apply, SKIP with a reason.
3. Put anything that changes each quarter (a version, a list of allowed values) in `standards/versions.json`, not in
   the script.
4. FAIL only for a rule that the standard states as a must. For things that need the judgement of a person, use WARN.
5. Test the check. Make a temporary project outside the repositories that breaks the rule, and show that it FAILs for
   the correct reason. Run both template repositories with `-Template`, and show that nothing new FAILs. Parse-check
   the script (`[System.Management.Automation.Language.Parser]::ParseFile`). For `check-host.sh`, run `bash -n`, then
   run it in a Docker `ubuntu:24.04` container.
6. In an organization playbook, put the checks of the organization in `org/checks.ps1` instead (their ids start with
   the organization id). Put their fixes in `org/retrofit.json`, and server checks in `org/check-host-org.sh`. Do not
   edit this script there. Change it in the base playbook (`templates/org/README.md`).
7. Add the check to the tables above. If it replaces a by-hand item, also add it to `checklists/release.md`. Give it a
   row (priority, rule, suggested action) in the map at the top of `retrofit-plan.ps1`. Then run
   `scripts/tests/run-tests.ps1`.

## Limits

These checks are text searches, not parsers. They find the usual mistakes, but not a determined workaround. These
can get past the checks: a raw query made from many small strings, a CDN address that the code makes at run time, or
a colour set under a different key. A PASS means "nothing found", not "proven safe". Code review stays the main gate.
