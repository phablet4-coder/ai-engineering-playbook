# Stack: React + TypeScript client

- React 18+, TypeScript `strict: true`, Vite, Vitest.
- API client is generated from `api/openapi.yaml` into `src/api/generated/`. Never edit generated files. Regenerate instead.
- All native or OS calls go through `src/platform.ts`. It exports one interface with two implementations: Tauri and browser fallback. Components never import Tauri APIs directly.
- Components are small and typed. Props interfaces named `<Component>Props`.
- Data fetching and mutations live in hooks under `src/hooks/`, not in components.
- No `any`. If a type is unclear, write `UNSURE:` in HANDOFF.md.
- PWA: keep `manifest.webmanifest` and a service worker working. Do not break the browser build for a Tauri-only feature.
- Tests: Vitest for hooks and logic. One test per acceptance criterion.
- Run `npm run typecheck && npm test` after each file.
