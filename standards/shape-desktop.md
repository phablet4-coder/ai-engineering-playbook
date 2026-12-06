# Desktop apps

This is the default shape of Org A. The apps run on Windows 11 laptops that Intune manages. They follow the build of the
reference app as it shipped.

## Stack

| Layer | Tool | Version | Used for |
|---|---|---|---|
| Desktop shell | Tauri | 2 | Windows apps, tray icon, MSI and setup .exe |
| App logic | Rust | stable (1.100), edition 2021 | Tauri back end, background agent, shared crates |
| UI | React + TypeScript | React 19, TS 5.7 | Every screen |
| UI build | Vite | 6 | Dev server and front-end bundle |
| UI kit | Tabler **or** `shared/ui` | Tabler 1.7 from the fork | See "UI kit" below |
| UI icons | lucide-react (shared/ui) or Tabler icons (Tabler) | lucide 0.468 | One icon set per app |
| Formatting | Prettier | 3.3.3, printWidth 120 | All TS, TSX, CSS, JSON |
| Windows data | PowerShell | 5.1 (in the box) | Read-only collectors run from Rust |
| HTTP client | reqwest | 0.13, native-tls | Uses the Windows certificate store |
| Update signing | ed25519-dalek | 2 | Signed release manifests |
| Code signing | signtool + RFC 3161 timestamp | Windows SDK | Every .exe and .msi |
| Dev tools | Node.js | 26 | Front-end build only |

Write device-side logic (collectors, rules, background agent, updater) in Rust, in shared crates. This overrides the
generic "Rust stays thin" rule. Keep the UI in React.

## UI kit

You can use any of these kits. Record your choice in the project profile.

| Kit | Model app | Use when |
|---|---|---|
| Tabler inside Tauri | A Tauri app that serves the built files of Tabler | The app should look the same as the Tabler web sites, or needs the appearance panel |
| `shared/ui` | A shared component package in the repo of the product | The app is a sibling of another app and shares its components |
| Your own kit | Your choice | See "Using your own UI kit" in `ui-appearance.md` |

For all kits, the appearance follows `ui-appearance.md` (admin defaults, personal changes, approved palette).

## Repository layout

| Folder | Holds |
|---|---|
| `apps/<app>/` | One Tauri app each: `src/` (React), `src-tauri/` (Rust, `tauri.conf.json`) |
| `apps/<service>/` | Background programs with no window (for example a SYSTEM agent) |
| `crates/<name>-core/` | Shared Rust: collectors, rules, data types |
| `shared/ui/` | Shared React components and styles (or the Tabler assets) |
| `config/` | Policy and service addresses as JSON data |
| `scripts/` | Build, sign, package and publish (PowerShell) |
| `docs/` | Status, release notes, decisions, deploy handoffs |
| `releases/<version>/` | Built installers and `SHA256SUMS` |

## Rules

- **Two audiences, two apps.** An app for users and a tool for staff are separate apps, also when they share code.
- **Collectors observe; one function judges.** Collectors only read. One `evaluate()` step changes findings into results.
  It uses rules from `config/*.json`.
- **PowerShell 5.1 for Windows data,** embedded in the Rust binary, read-only.
- **No new Tauri permissions** without a written reason.
- **Background work runs as a Windows service or SYSTEM task.** Thus, the work does not stop when the user closes the
  window.
- **One version number for every app in a release.**
- **Help guides ship inside the app** (`public/help/`). Make them from the real source with sample data. Never bundle
  the staff guide in the user app.

## Build, signing, release and updates

- **Versioning:** MAJOR.MINOR.PATCH, one number for each product. Only fixes = PATCH. All new items, new data too =
  MINOR. Breaking changes = MAJOR. 1.0.0 = the first pilot build. Each release gets a section in
  `docs/RELEASE-NOTES.md` before the build.
- **Build and sign:**
  1. `tauri build` makes the MSI (WiX) and the setup .exe (NSIS).
  2. `sign-file.ps1` signs each .exe and .msi with signtool, SHA-256, and an RFC 3161 timestamp (DigiCert, with Sectigo
     as the fallback). If no timestamp server answers, the build fails.
  3. The installers, the test certificate and `SHA256SUMS` go into `releases/<version>/`.
  4. Test builds use a self-signed certificate that each PC trusts one time. Pilot and production use a real
     code-signing certificate.
  5. Never put private signing keys in the repo or on a server. Never give them to an AI tool.
- **Release:** Intune in rings: about 10, then 100, then all users. `package-intune.ps1` makes the .intunewin. If a
  background service is part of the install, ship the MSI.
- **Remote updates:** the app checks for updates each 4 hours. It verifies an Ed25519-signed manifest and the SHA-256 of
  the package. It installs at an idle time. If the install fails, it does a rollback automatically. Intune has a
  registry off switch that the server cannot override. The app keeps the current and the previous release, so rollback
  works offline.
