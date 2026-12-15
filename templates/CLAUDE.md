# <Project name>

Core rules: `.ai/core/RULES.md`. Owner: <Personal | Org A | Org B | your organization>; owner rules in `.ai/standards/`.
This file holds current project rules only. Open work: `docs/CURRENT-STATUS.md`.
Decisions: `docs/decisions.md`. History: `docs/history.md`.

## This project
- What it is, in one or two sentences.
- Stack file: `.ai/stacks/<stack>.md`. Spec: `docs/SPEC.md`.
- Tests: `<exact command>`. Baseline: <N passed on YYYY-MM-DD>.
- Security scan: `pwsh .ai/tools/security-scan.ps1` (`.ai/checklists/security.md`). Last result: <pass on YYYY-MM-DD>.
- Security probe (apps with pages or an API): `pwsh .ai/tools/security-probe.ps1 -Target <http://service:port> -Network <compose network> -Paths <pages that take input>`. Last result: <pass on YYYY-MM-DD>.
- Deploy: `<pointer to docs/deployment.md>`.

## Rules that are easy to break here
- Only rules a new session would get wrong without being told. One line each.

## Agent roles
- Reviewing work from the local model: read `.ai/tasks/<id>.md` and `.ai/HANDOFF.md`
  first, then the diff. Check HANDOFF claims against real test output.
- Sensitive files the local model never gets: <money math, auth, privacy boundary files>.

## Intentional, don't fix
- Things that look wrong but are deliberate. One line each, with the reason.
