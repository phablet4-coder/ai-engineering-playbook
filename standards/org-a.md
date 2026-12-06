# Org A

An example organization: a school with Windows 11 laptops managed by Intune. **Students are minors.** Replace this file with your own organization's defaults.

## Defaults

| Decision | Org A default |
|---|---|
| App shape | Desktop. A web side, if any, is for staff only |
| Server OS | Ubuntu 24.04 LTS |
| Web server | nginx (Ubuntu package) |
| PHP | Version rule in `server-baseline.md`. Ubuntu 24.04 ships 8.3, so use the Ondřej Surý PPA for 8.4 or later |
| Database | SQL Server 2025 on Ubuntu (Express for pilots and small apps, Standard for production) |
| Sign-in (protected apps) | Kanidm until the app is registered in Entra ID, then Entra ID only |
| Desktop delivery | Signed MSI through Intune rings (see `shape-desktop.md`) |
| Secrets | Root-only files (mode 600) on hosts now; Azure Key Vault after the Azure move |
| Backups and monitoring | Required: see `server-baseline.md` |
| Hosting, later | Azure. The app layers stay; the hosting layer changes |

## Org A-only rules

- **Student safety.** Student-facing apps show plain status only: never folder or task names, schedules, server names,
  IP addresses, what is collected beyond what the screen shows, or how limits are enforced. Any change to a student
  screen goes through the plan-first gate.
- **Fonts on student pages.** Any web page or app screen a student uses serves its fonts from our own server or from
  inside the app. No Google Fonts or other third-party font calls, so students' addresses are never sent elsewhere.
  Staff-only web sites may use Google Fonts.
- **Collect only what a screen needs,** keep it only as long as a written rule says, and purge on a schedule.
- **Defender ASR blocks** are fixed in Intune policy, never worked around in the app.

