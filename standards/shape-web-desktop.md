# Web and desktop apps

A desktop app that must also have a web side. The worked example is the reference app. It has a device agent and a
desktop receiver, a staff admin web site and the upload API.

## How the pieces fit

Desktop apps and devices -> nginx (TLS, rate limits, sign-in gate) -> PHP API or admin pages -> SQL Server stored
procedures. Devices upload with their own tokens. Staff sign in through the provider of the organization
(`identity.md`).

## Rules

- Follow `shape-desktop.md` for the desktop apps. Follow `shape-web.md` for the web side.
- **The web side is for staff only** (admin and technician sites). Students and families never get a web side of an
  Org A desktop app.
- One version number for the full product: the apps and the server side ship together.
- A kill switch for each remote action. You can set the switch without a new build.
- The API contract is written and has versions. Old versions continue to work.

## AI-assisted workflow

This section applies to **every** project, for all shapes. The tool roles in `decisions/tool-roles.md` apply. These rules
also apply:

- **Every repo has** these files: `CLAUDE.md` (the authority, with an "intentional, don't fix" list), `GEMINI.md`
  (repeats only what its role needs), `docs/CURRENT-STATUS.md`, `docs/decisions.md`, `docs/history.md` and
  `.ai/decisions/project-profile.md`. For all that ships, it also has `docs/CHANGELOG.md` and `docs/RELEASE-NOTES.md`.
  Read CLAUDE.md and CURRENT-STATUS.md at the start of each session. Update the docs after each milestone.
- **Gates:**
  1. Plan first: schema, sign-in, uploads, update signing, or anything that a student sees -> an independent design
     review by a second model before you write files.
  2. Review before presenting: get an independent review by a second model, and give it the diff. Fix CRITICAL and HIGH
     findings. If a MEDIUM or LOW finding is simple to fix, fix it. Report each finding as fixed, won't fix (reason) or
     follow-up. Give the reviewer the code, not your conclusion.
  3. Tests for critical logic. Claude decides what goes in them.
  4. Branch first, then commit. Ask before you push, open a pull request or merge.
- **Never send to an outside AI service:** real device names or serials, student or staff data, secrets, host configs
  with addresses or keys, or inbound documents from other teams.

## Engineering conventions

These conventions apply to every project.

- Policy is data, not code: thresholds, allow-lists and switches are in `config/*.json` or in a settings table.
- Service addresses come from config. Never type them into code.
- Changes are additive. Remove something only with a written decision.
- Make a backup before a big change. Make a verified database backup before each SQL run on production.
- Write the release notes before the build. Update the tracking docs after each milestone.
- Use plain language in each user screen, doc and email.
- Each command that you give to a person tells which folder to run it from.
- Before a push, scan each diff for secrets and real device names.
