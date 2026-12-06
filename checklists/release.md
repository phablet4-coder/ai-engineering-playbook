# Before every release (Org A and Org B)

Run the checkers first; they cover what a script can see. Then tick the by-hand items. Details:
`scripts/README-check-standard.md`.

1. On the dev PC, from any folder: `~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder>`. No FAIL.
   Every WARN is fixed or has a reason written in the release notes. ACCEPTED lines are covered by an approved exception
   file (`.ai/decisions/exception-*.md`, template `templates/exception.md`) whose review date has not passed.
2. On each test and production server (web apps): `sudo bash check-host.sh --versions versions.json --host <each public
   name> --secrets <secrets folder>`. No FAIL.

| Release item | Checked by |
|---|---|
| The project profile matches what was built (organization, shape, sign-in, UI kit, versions) | `profile.*`, `version.agree`; the rest by hand |
| PHP is 8.4 or later and within two minor versions of the newest release | `php.version` (repo), `check-host.sh` `php.version` (server) |
| Every database call goes through a stored procedure | `sql.php-procs-only`, `sql.migrations` |
| Each login can only run its own procedures | By hand: run the SQL test file on the test database |
| Database clients use `Encrypt=yes` and `TrustServerCertificate=no` | `secrets.trust-cert`, `secrets.encrypt` |
| Secrets are outside every web root, in root-only files, and none are in Git | `secrets.*`, `identity.secrets`; `check-host.sh` `secrets.modes`, `secrets.webroot` |
| Only the six approved colours are offered | `colours.primary`; dark-mode link shades by hand |
| Tabler served from the project at the recorded version; no CDN | `tabler.assets`, `tabler.version`, `assets.no-cdn` |
| Student pages and screens load no third-party fonts and show plain status only | `fonts.students`; plain status by hand |
| `nginx -t` passes; SELinux (Oracle Linux) or AppArmor (Ubuntu) is enforcing | `check-host.sh` `nginx.test`, `mac.enforcing` |
| Org B protected apps: behind the portal, no LDAP or SAML code, restricted users denied, roles by the session's stable ID | `orgb.*`; role source and admin full access by hand (details in Org B's repo) |
| Org A protected apps: Kanidm only until Entra ID is approved; provider from config | `identity.config`; the provider choice by hand |
| Desktop: installers signed with a timestamp; first Intune ring first | `desktop.signing`; the ring by hand |
| No new Tauri permission without a written reason | `desktop.permissions` |
| Every data type has a retention period and a scheduled purge | `docs.data-inventory`, `sql.purge`; `check-host.sh` `purge.timer` |
| Nightly backups, a restore test this month, Uptime Kuma alerts (Org A) | By hand |
| Release notes written and the version bumped | `version.release-notes`, `version.agree` |
| The change went to the test site or the first ring first | By hand |
| A second tool reviewed the change; the diff was scanned for secrets and real device names | By hand (the secret scans above help) |
