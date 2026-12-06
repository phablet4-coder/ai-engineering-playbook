# Stack: Tauri 2 shell

- Tauri 2.x. Pin the version in `Cargo.toml` and `package.json`.
- Frontend lives in `src/` (see `react-ts-client.md`). Rust lives in `src-tauri/`.
- Rust code: commands and plugin setup only. No business logic. (Org A and Org B: device-side logic is Rust in shared crates; see `standards/shape-desktop.md`.)
- Every Rust command is small, returns `Result<T, String>`, and has a matching wrapper in `src/platform.ts`.
- `src-tauri/capabilities/default.json`: start with `core:default`. Add one permission per feature and name the feature in a comment.
- Never use broad filesystem or shell scopes. Scope paths to the app's own folder.
- WebViews differ by OS (WebView2 on Windows, WebKit on Mac). Avoid bleeding-edge CSS and test on both before calling a task done.
- Dev: `npm run tauri dev`. Build: `npm run tauri build`.
- Mobile: `tauri android init` / `tauri ios init` only when the task says so.
- Do not touch signing, updater or bundle identity settings. Leave a note in HANDOFF.md.
- Background work runs as a service or scheduled task, so closing the window never stops it.
- Every .exe and .msi is code-signed with a timestamp. The build fails if signing fails.
- Remote updates verify a signed manifest and the package hash, install when idle, and roll back on failure.
