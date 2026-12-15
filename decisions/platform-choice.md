# Platform choice: Tauri first, by situation

The default shell is Tauri 2 with a React + TypeScript frontend.
For Org A and Org B projects, `standards/README.md` decides where it is different from this file.
The same frontend must also run in a plain browser (PWA). See rule 4.

## Pick Tauri when
- The audience is known and will install the app (internal users, managed devices, power users, existing customers).
- The app needs OS access: files, tray, notifications, local services, local models.
- The app should work offline or communicate with something on the user's machine.
- You already build and sign Tauri apps for other work.

## Pick plain web / PWA when
- People must get to the app from a link with no install (public, unknown audience).
- The work to install the app would cause fewer sign-ups.
- Nothing needs the OS.

## Rules that apply either way
1. Use one OpenAPI contract (`api/openapi.yaml`). The frontend uses the generated client.
2. Keep Rust thin: shell, plugins and permissions only.
3. Give capabilities least privilege. Add a permission only when a feature needs it.
4. Send native calls through `src/platform.ts`. It has a Tauri version and a browser fallback, so the browser build never breaks.
5. Mobile: for utility apps, try Tauri mobile first. Test on a real device before you promise anything. Use Expo only if the app needs a native feel that Tauri's webview cannot give.

## Not the local model's job
Code signing, notarization, updater setup, store submission, CI for iOS.
The reviewer (Claude Code) or you do these tasks.
