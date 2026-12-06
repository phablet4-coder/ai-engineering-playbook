# Engineering conventions

Apply to every project. Owner standards may be stricter.

## Code and config
- Policy is data, not code: thresholds, allow-lists and switches live in config files or a settings table.
- Service addresses and provider details come from config, never typed into code.
- Two audiences, two apps: a user-facing app and a staff tool are separate apps, even when they share code.
- Every remote action (an update, a push to devices, a scheduled job) has a kill switch that works without a new build.
- Every screen, doc and email follows ASD-STE100 Simplified Technical English (`core/writing.md`).
- Every command given to a person says which folder to run it from.
- Help guides ship inside the app, generated from the real source with sample data. Staff guides never ship in a user app.

## Versioning and releases
- MAJOR.MINOR.PATCH, one number per product. Fixes only: PATCH. Anything new, including new data: MINOR. Breaking: MAJOR.
- Release notes are written before the build, not after.
- Every pinned version (language, framework, UI kit, database) is reviewed quarterly and the result recorded.

## Environments
- Every web app has a test site and a production site, each with its own database. Changes go to test first.

## Data
- Collect only what a screen needs.
- Every project keeps a data inventory: what is collected, why, who can read it, how long it is kept.
- Every data type has a written retention period, enforced by a scheduled purge, unless it is deliberately permanent and the decision says so.

## Databases
- One login per role (app, admin, reader, maintenance), each granted only what it needs.
- Migrations can run twice safely.
- Test scripts run inside a transaction that always rolls back: test database first, then production.
- A verified backup before every production change.

## Hosts
- Deploy scripts have check, apply, verify and rollback steps, and refuse to run if a check fails.
- Each release has a deploy handoff: every step, its command and the expected output.
- Changes to SSH, the firewall or the VPN run under a rollback timer, cancelled only after a fresh login works.
- One session changes a host at a time. Ask before anything that can't be undone.
- Mandatory access control (SELinux, AppArmor) stays enforcing. Fix the policy, never switch to permissive.

## Instruction files
- CLAUDE.md includes an "Intentional, don't fix" list for things that look wrong but are deliberate.
