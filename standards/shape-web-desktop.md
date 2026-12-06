# Web and desktop apps

A desktop app that also needs a web side. The worked example is the reference app: a device agent and a desktop receiver plus its staff admin web site and the upload API.

## How the pieces fit

Desktop apps and devices -> nginx (TLS, rate limits, sign-in gate) -> PHP API or admin pages -> SQL Server stored
procedures. Devices upload with their own tokens; staff sign in through the organization's provider (`identity.md`).

## Rules

- Follow `shape-desktop.md` for the desktop apps and `shape-web.md` for the web side.
- **The web side is for staff only** (admin and technician sites). Students and families never get a web side of an
  Org A desktop app.
- One version number for the whole product: the apps and the server side ship together.
- A kill switch for every remote action, settable without shipping a new build.
- The API contract is written down and versioned; old versions keep working.

## AI-assisted workflow

Applies to **every** project, whatever its shape. The tool roles in `decisions/tool-roles.md` apply. On top of them:

- **Every repo has** `CLAUDE.md` (the authority, with an "intentional, don't fix" list), `GEMINI.md` (repeats only what
  its role needs), `docs/CURRENT-STATUS.md`, `docs/decisions.md` and `docs/history.md`, plus `docs/CHANGELOG.md` and
  `docs/RELEASE-NOTES.md` for anything that ships. CLAUDE.md and CURRENT-STATUS.md are read at the start of every
  session; the docs are updated after every milestone. Plus `.ai/decisions/project-profile.md`.
- **Gates:**
  1. Plan first: schema, sign-in, uploads, update signing, or anything a student sees -> an independent design review by a second
     model before writing files.
  2. Review before presenting: an independent review by a second model, given the diff. Fix CRITICAL and HIGH; fix MEDIUM and LOW when
     simple; report each finding as fixed, won't fix (reason) or follow-up. Give the reviewer the code, not your conclusion.
  3. Tests for critical logic; Claude decides what goes in.
  4. Branch first, then commit. Ask before pushing, opening a pull request or merging.
- **Never send to an outside AI service:** real device names or serials, student or staff data, secrets, host configs
  with addresses or keys, or inbound documents from other teams.

## Engineering conventions

Apply to every project.

- Policy is data, not code: thresholds, allow-lists and switches live in `config/*.json` or a settings table.
- Service addresses come from config, never typed into code.
- Changes are additive. Remove only with a written decision.
- Back up before a big change, and take a verified database backup before every production SQL run.
- Release notes before the build; tracking docs updated after every milestone.
- Plain language in every user screen, doc and email.
- Every command given to a person says which folder to run it from.
- Scan every diff for secrets and real device names before a push.
