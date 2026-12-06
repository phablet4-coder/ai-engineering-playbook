# Platform choice: Tauri first, by situation

Default shell is Tauri 2 with a React + TypeScript frontend.
Org A and Org B projects: `standards/README.md` decides instead, where it differs from this file.
The same frontend must also run in a plain browser (PWA). See rule 4.

## Pick Tauri when
- The audience is known and will install the app (internal users, managed devices, power users, existing customers).
- The app needs OS access: files, tray, notifications, local services, local models.
- The app should work offline or talk to something on the user's machine.
- You are already building and signing Tauri apps for other work.

## Pick plain web / PWA when
- People must reach it from a link with zero install (public, unknown audience).
- Install friction would cost sign-ups.
- Nothing needs the OS.

## Rules that apply either way
1. One OpenAPI contract (`api/openapi.yaml`). Frontend uses the generated client.
2. Rust stays thin. Shell, plugins and permissions only.
3. Capabilities are least privilege. Add a permission only when a feature needs it.
4. Native calls go through `src/platform.ts`. It has a Tauri version and a browser fallback, so the browser build never breaks.
5. Mobile: try Tauri mobile first for utility apps. Test on a real device before promising anything. Use Expo only if the app needs a native feel Tauri's webview cannot give.

## Not the local model's job
Code signing, notarization, updater setup, store submission, CI for iOS.
Those go to the reviewer (Claude Code) or to you.
