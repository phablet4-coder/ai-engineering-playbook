# Org A

An example organization: a school with Windows 11 laptops that Intune manages. **Students are minors.** Replace this file
with the defaults of your own organization.

## Defaults

| Decision | Org A default |
|---|---|
| App shape | Desktop. If the app has a web side, the web side is for staff only |
| Server OS | Ubuntu 24.04 LTS |
| Web server | nginx (Ubuntu package) |
| PHP | Version rule in `server-baseline.md`. Ubuntu 24.04 has 8.3, so use the Ondřej Surý PPA for 8.4 or later |
| Database | SQL Server 2025 on Ubuntu (Express for pilots and small apps, Standard for production) |
| Sign-in (protected apps) | Kanidm until the app has a registration in Entra ID. After that, Entra ID only |
| Desktop delivery | Signed MSI through Intune rings (see `shape-desktop.md`) |
| Secrets | Root-only files (mode 600) on hosts now; Azure Key Vault after the move to Azure |
| Backups and monitoring | Required: see `server-baseline.md` |
| Hosting, later | Azure. The app layers stay the same; the hosting layer changes |

## Org A-only rules

- **Student safety.** Apps that students use show plain status only. They never show folder or task names, schedules,
  server names or IP addresses. They never show what the app collects beyond what the screen shows, or how the app
  enforces limits. Each change to a student screen goes through the plan-first gate.
- **Fonts on student pages.** Each web page or app screen that a student uses gets its fonts from our own server or from
  the app itself. Do not use Google Fonts or other third-party font calls. Thus, no other site gets the addresses of
  students. Staff-only web sites can use Google Fonts.
- **Collect only what a screen needs.** Keep data only for the time that a written rule gives. Purge it on a schedule.
- **Defender ASR blocks.** Fix them in Intune policy. Never use a workaround in the app.
