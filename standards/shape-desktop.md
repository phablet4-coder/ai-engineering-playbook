# Desktop apps

Org A's default shape. Windows 11 laptops managed by Intune. Built the way the reference app shipped.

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
| HTTP client | reqwest | 0.13, native-tls | Uses Windows' own certificate store |
| Update signing | ed25519-dalek | 2 | Signed release manifests |
| Code signing | signtool + RFC 3161 timestamp | Windows SDK | Every .exe and .msi |
| Dev tools | Node.js | 26 | Front-end build only |

Device-side logic (collectors, rules, background agent, updater) is Rust in shared crates; this overrides the generic
"Rust stays thin" rule. The UI stays React.

## UI kit

Any of these is allowed; record the choice in the project profile.

| Kit | Model app | Use when |
|---|---|---|
| Tabler inside Tauri | A Tauri app serving Tabler's built files | The app should match the Tabler web sites, or needs the appearance panel |
| `shared/ui` | A shared component package in the product's repo | The app is a sibling of another app and shares its components |
| Your own kit | Your choice | See "Using your own UI kit" in `ui-appearance.md` |

Whichever kit, appearance follows `ui-appearance.md` (admin defaults, personal changes, approved palette).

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
| `releases/<version>/` | Built installers plus `SHA256SUMS` |

## Rules

- **Two audiences, two apps.** A user-facing app and a staff tool are separate apps, even when they share code.
- **Collectors observe; one function judges.** Collectors only read. A single `evaluate()` step turns findings into
  results, using rules from `config/*.json`.
- **PowerShell 5.1 for Windows data,** embedded in the Rust binary, read-only.
- **No new Tauri permissions** without a written reason.
- **Background work runs as a Windows service or SYSTEM task,** so closing the window never stops it.
- **One version number for every app in a release.**
- **Help guides ship inside the app** (`public/help/`), generated from the real source with sample data. The staff guide
  is never bundled in the user app.

## Build, signing, release and updates

- **Versioning:** MAJOR.MINOR.PATCH, one number per product. Fixes only = PATCH; anything new, including new data = MINOR;
  breaking = MAJOR; 1.0.0 = first pilot build. Each release gets a section in `docs/RELEASE-NOTES.md` before it is built.
- **Build and sign:**
  1. `tauri build` produces the MSI (WiX) and setup .exe (NSIS).
  2. `sign-file.ps1` signs every .exe and .msi with signtool, SHA-256, plus an RFC 3161 timestamp (DigiCert, Sectigo
     fallback). The build fails if no timestamp server answers.
  3. Installers, the test certificate and `SHA256SUMS` go to `releases/<version>/`.
  4. Test builds use a self-signed certificate each PC trusts once. Pilot and production use a real code-signing
     certificate.
  5. Private signing keys never go in the repo, on a server or to an AI tool.
- **Release:** Intune (`package-intune.ps1` builds the .intunewin) in rings: about 10, then 100, then everyone. Ship the
  MSI when a background service is part of the install.
- **Remote updates:** check every 4 hours, verify an Ed25519-signed manifest and the package SHA-256, install when idle,
  roll back automatically on failure. Intune holds a registry off switch the server cannot override. Current and previous
  release are kept, so rollback works offline.
