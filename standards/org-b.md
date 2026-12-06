# Org B

An example organization: on-premises web apps behind a portal for staff and students. Replace this file with the
defaults of your own organization.

## Defaults

| Decision | Org B default |
|---|---|
| App shape | Web, server-rendered PHP |
| Hosting | On-premises |
| Server OS | Oracle Linux 9, SELinux enforcing |
| Web server | nginx |
| PHP | Version rule in `server-baseline.md`. Install from Oracle Linux AppStream. Use the Remi repository only when AppStream has no version that meets the rule |
| Database | SQL Server 2025 on a **Windows Server** host (Express for pilots and small apps, Standard for production). PHP connects with Microsoft ODBC Driver 18 and `pdo_sqlsrv`, with `Encrypt=yes` and `TrustServerCertificate=no` |
| Sign-in (protected apps) | Behind the portal; the app reads the portal session (details in the repo of Org B; see `identity.md`) |
| Roles | Communities come from the session. Restricted users have no access to protected apps. The roles admin, editor and viewer are assigned for each app. Admin has full access to each protected app (details in the repo of Org B) |
| Kanidm | Org B never uses it |
| Web UI | Tabler (see `ui-appearance.md`) |
| Secrets | `.env`-style files **outside** each web root. Only the service account of the app can read them |
| Uptime and backups | Out of scope: a different Org B team operates them |

## Org B-only rules

- **Public vs protected.** Public apps (no sign-in) never touch the session of the portal or Active Directory. Protected
  apps are behind the portal. No app has its own login page, LDAP code or SAML code.
- **Data retention still belongs to the app.** Uptime and backups are the job of a different team. But each data type
  still has a written retention period and a scheduled purge in the app.
- **SELinux stays enforcing.** If SELinux blocks nginx or PHP-FPM, fix the policy (booleans, file contexts). Never change
  to permissive.
- **Check driver support.** At the start of the project, compare the driver support for Oracle Linux 9 (ODBC Driver 18,
  `pdo_sqlsrv`) with the supported-platform list of Microsoft. Record the versions in the project profile.
