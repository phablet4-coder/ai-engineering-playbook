# Org B

An example organization: on-premises web apps behind a staff and student portal. Replace this file with your own organization's defaults.

## Defaults

| Decision | Org B default |
|---|---|
| App shape | Web, server-rendered PHP |
| Hosting | On-premises |
| Server OS | Oracle Linux 9, SELinux enforcing |
| Web server | nginx |
| PHP | Version rule in `server-baseline.md`. Install from Oracle Linux AppStream; use the Remi repository only when AppStream has no version that meets the rule |
| Database | SQL Server 2025 on a **Windows Server** host (Express for pilots and small apps, Standard for production). PHP connects with Microsoft ODBC Driver 18 and `pdo_sqlsrv`, using `Encrypt=yes` and `TrustServerCertificate=no` |
| Sign-in (protected apps) | Behind the portal, reading its session (details in Org B's repo; see `identity.md`) |
| Roles | Communities from the session; restricted users have no access to protected apps. Roles admin, editor, viewer assigned per app; admin has full access to every protected app (details in Org B's repo) |
| Kanidm | Never used at Org B |
| Web UI | Tabler (see `ui-appearance.md`) |
| Secrets | `.env`-style files kept **outside** every web root, readable only by the app's service account |
| Uptime and backups | Out of scope: a separate Org B team runs them |

## Org B-only rules

- **Public vs protected.** Public apps (no sign-in) never touch the portal's session or Active Directory. Protected apps sit
  behind the portal; no app has its own login page, LDAP code or SAML code.
- **Data retention still belongs to the app.** Uptime and backups are another team's job, but every data type still has a
  written retention period and a scheduled purge built into the app.
- **SELinux stays enforcing.** When nginx or PHP-FPM is blocked, fix the policy (booleans, file contexts), never switch to
  permissive.
- **Check driver support** for Oracle Linux 9 (ODBC Driver 18, `pdo_sqlsrv`) against Microsoft's supported-platform list at
  project start, and record the versions in the project profile.
