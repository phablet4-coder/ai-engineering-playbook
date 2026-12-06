# Before every release (Org A and Org B)

Run the checkers first. They check what a script can see. Then tick the items that you check by hand. For details, see
`scripts/README-check-standard.md`.

1. On the dev PC, run this command from any folder:
   `~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder>`. The result must have no FAIL. Fix each
   WARN, or write its reason in the release notes. Each ACCEPTED line must have an approved exception file
   (`.ai/decisions/exception-*.md`, template `templates/exception.md`). The review date of that file must not be in the
   past.
2. For web apps, run this command on each test and production server:
   `sudo bash check-host.sh --versions versions.json --host <each public
   name> --secrets <secrets folder>`. The result must have no FAIL.

| Release item | Checked by |
|---|---|
| The project profile matches the built project (organization, shape, sign-in, UI kit, versions) | `profile.*`, `version.agree`; the rest by hand |
| PHP is 8.4 or later and within two minor versions of the newest release | `php.version` (repo), `check-host.sh` `php.version` (server) |
| Every database call uses a stored procedure | `sql.php-procs-only`, `sql.migrations` |
| Each login can only run its own procedures | By hand: run the SQL test file on the test database |
| Database clients use `Encrypt=yes` and `TrustServerCertificate=no` | `secrets.trust-cert`, `secrets.encrypt` |
| Secrets are outside every web root, in root-only files, and none are in Git | `secrets.*`, `identity.secrets`; `check-host.sh` `secrets.modes`, `secrets.webroot` |
| The app offers only the six approved colours | `colours.primary`; dark-mode link shades by hand |
| The project serves Tabler itself, at the recorded version, and not from a CDN | `tabler.assets`, `tabler.version`, `assets.no-cdn` |
| Student pages and screens load no third-party fonts and show plain status only | `fonts.students`; plain status by hand |
| `nginx -t` passes; SELinux (Oracle Linux) or AppArmor (Ubuntu) is enforcing | `check-host.sh` `nginx.test`, `mac.enforcing` |
| Org B protected apps: behind the portal, no LDAP or SAML code, restricted users denied, roles checked against the stable person ID from the session | `orgb.*`; role source and admin full access by hand (details in Org B's repo) |
| Org A protected apps: Kanidm only until Entra ID is approved; provider from config | `identity.config`; the provider choice by hand |
| Desktop: installers have a signature with a timestamp; the release goes to the first Intune ring first | `desktop.signing`; the ring by hand |
| No new Tauri permission without a written reason | `desktop.permissions` |
| Every data type has a retention period and a scheduled purge | `docs.data-inventory`, `sql.purge`; `check-host.sh` `purge.timer` |
| Nightly backups, a restore test this month, Uptime Kuma alerts (Org A) | By hand |
| Release notes written and the version bumped | `version.release-notes`, `version.agree` |
| The change went to the test site or the first ring first | By hand |
| A second tool reviewed the change. Someone scanned the diff for secrets and real device names | By hand (the secret scans above help) |
