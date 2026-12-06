# Organization standards

An organization standard sits on top of the core rules (`core/RULES.md`) and the generic stack files. It fixes the
choices an organization makes once for all its apps: app shape, sign-in, UI kit, servers. This folder ships with two
**example organizations**, Org A (desktop apps for a school with managed Windows laptops) and Org B (on-premises web apps
behind a portal), so the decision tree, the checkers and the MCP server have something real to work with. Replace them
with your own: see "Adapting this to your organization" below.

New projects follow the standard from the start. Existing projects move onto it through
[`checklists/retrofit.md`](../checklists/retrofit.md), at a pace the owner decides; until an item is fixed or accepted as
an exception, they keep what they have.

Where these files differ from the generic playbook (`stacks/`, `decisions/platform-choice.md`, `AGENTS.md`), these files
win. If your organization has a reference app, name it here: when a rule here and that code disagree, check which is
right and fix the other.

## The decision tree

Answer these in order at the start of every project. `/new-project` asks them and writes the answers to
`.ai/decisions/project-profile.md` (template: `templates/project-profile.md`). Every tool (Claude Code, `agy`, Aider)
reads that profile before working.

### 1. Which organization owns it?

Every project has exactly one owning organization. A project never serves both.

| Organization | Default app shape | Read |
|---|---|---|
| Org A | Desktop | [`org-a.md`](org-a.md) |
| Org B | Web (PHP) | [`org-b.md`](org-b.md) |

Any other shape (an Org A web-only app, an Org B desktop app) needs a written exception (see "Exceptions" below).

### 2. What shape is the app?

| Shape | When | Read |
|---|---|---|
| Desktop only | Org A default. Runs on managed Windows laptops | [`shape-desktop.md`](shape-desktop.md) |
| Web only | Org B default | [`shape-web.md`](shape-web.md) |
| Web and desktop | A desktop app that also needs a staff web side | [`shape-web-desktop.md`](shape-web-desktop.md) |

The web side of an Org A desktop app is for staff only.

### 3. Does it need sign-in, and through what?

An app is **protected** if people must sign in to use it, and **public** if they don't.

| Organization | Protected apps sign in through | Read |
|---|---|---|
| Org A | Entra ID once the app is registered there; Kanidm only until then | [`identity.md`](identity.md) |
| Org B | The Org B portal: the app sits behind it and reads its session | [`identity.md`](identity.md) |

### 4. Which UI kit?

| App part | UI kit | Read |
|---|---|---|
| Web site | Tabler by default, or your own kit. Record which in the profile | [`ui-appearance.md`](ui-appearance.md) |
| Desktop app | Tabler inside Tauri, a shared `shared/ui` package, or your own kit. Record which in the profile | [`shape-desktop.md`](shape-desktop.md), [`ui-appearance.md`](ui-appearance.md) |

Using a kit other than Tabler: [`ui-appearance.md`](ui-appearance.md), "Using your own UI kit".

### 5. Servers

Every web server follows [`server-baseline.md`](server-baseline.md): OS, nginx, the PHP version rule, SQL Server, SELinux
or AppArmor, secrets, and (Org A only) backups and monitoring.

## Rules that apply to every project

- **Stack core:** nginx, PHP (version rule in `server-baseline.md`), plain PHP with no framework, Microsoft SQL Server
  with stored procedures only. Desktop apps: Tauri 2, Rust, React and TypeScript.
- **Process:** the AI-assisted workflow, gates and conventions in [`shape-web-desktop.md`](shape-web-desktop.md#ai-assisted-workflow)
  apply to every project, whatever its shape.
- **Test before production:** every web app has a test site and a production site. Changes go to test first.
- **Check before release:** `check-standard` must pass (no FAIL) before every release. On the dev PC, from any folder:
  `~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder>`; on each server, `bash check-host.sh`. What they
  check, and the items still done by hand: `scripts/README-check-standard.md` and `checklists/release.md`.
- **No real student or staff data** in docs, tests, examples, fixtures or Git.

## Where this overrides the generic playbook

| Generic playbook says | This standard says | Why |
|---|---|---|
| Rust stays thin; logic in TypeScript or PHP (`stacks/tauri.md`, `AGENTS.md`) | Device-side logic is Rust in shared crates; the UI stays React | Agents run as a Windows service with no web view and read Windows data directly |
| `api/openapi.yaml` and a generated client | One written API contract per product, versioned paths, additive changes | The written contract is the source of truth |
| PDO with prepared statements | Stored procedures only, one SQL login per role | Least privilege in the database itself |
| PHP framework: set per project | Plain PHP, no framework | Small enough for one person to read and review |
| Docker runs every service | Docker for local development only; servers run native packages | The servers are managed as ordinary hosts |
| React 18+ | React 19 | The pinned version |

## Starting a new project

Do `checklists/project-setup.md` first, then:

- [ ] Feature branch; never commit app work to the default branch.
- [ ] Fill in `.ai/decisions/project-profile.md` (organization, shape, sign-in, UI kit, hosts). Write any exception
      decisions and get the owner's approval before code.
- [ ] Copy the layout from your organization's reference app, if it has one.
- [ ] Write `CLAUDE.md` from `templates/CLAUDE.md` (including its "Intentional, don't fix" list) and `GEMINI.md` from
      `templates/GEMINI.md`. CLAUDE.md is the authority; GEMINI.md repeats only what its role needs.
- [ ] Create the standard docs from `templates/`: `docs/CURRENT-STATUS.md`, `docs/decisions.md`, `docs/history.md`, and,
      for anything that ships, `docs/CHANGELOG.md` and `docs/RELEASE-NOTES.md`. Versioning rules: `core/engineering.md`.
- [ ] If minors use it (Org A), write the student-safety rules down.
- [ ] Copy the UI kit's files into the project (Tabler, the `shared/ui` tokens, or your own kit), plus the Prettier config.
- [ ] Desktop: set up code signing and the release packaging for your device management tool.
- [ ] Database: one migration folder, one login per role, a test-script file that rolls back.
- [ ] Protected app: set up sign-in per `identity.md` (Kanidm groups and an oauth2-proxy client at Org A; behind the
      portal, with per-app roles and full access for admins, at Org B).
- [ ] Write the data inventory: what is collected, why, who can read it, how long it is kept.
- [ ] Get an independent design review from a second model before the first line of code.
- [ ] Set version 0.1.0 and write its release-notes section before the first build.

## Exceptions

A departure from any rule here needs a written decision in the project's `.ai/decisions/` folder, approved by the owner
**before** any code is written. The decision says what rule it departs from, why, and when it will be reviewed: at most one year after approval.

When the departure is something `check-standard` reports, write it from [`templates/exception.md`](../templates/exception.md)
as `.ai/decisions/exception-<short-name>.md`, one file per exception. Its header lines name the check ids it covers,
its kind (`accepted`: permanent and deliberate; `later`: fixed at a named event, given on an `Until` line), who approved
it and when, and a review date. While the file is valid and the review date has not passed, `check-standard` shows the
listed FAIL or WARN lines as ACCEPTED, which does not block a release. An existing app collects its exceptions while it
is retrofitted (`checklists/retrofit.md`).

## Changing the standard

Anyone on the team may change these files through a pull request. The owner is told about every change (mention them in
the pull request). Changes apply to new projects from the date they merge.

## Quarterly version review

Every quarter, check each pinned version (Tauri, Rust, React, PHP, nginx, SQL Server, the UI kit, Kanidm, Node.js)
against what is current, decide what moves, and record the result here. Then update [`versions.json`](versions.json)
(the pinned versions, the newest PHP release, the approved colours and the default Tauri permissions) and its `reviewed`
date: `check-standard` and `check-host.sh` read their rules from it, so the PHP two-versions rule is only as current as
that file.

| Quarter | Reviewed by | Result |
|---|---|---|
| 2026 Q4 | The owner | Baseline set (this standard) |

## The tools built on this folder

- `scripts/check-standard.ps1` checks a project against its profile and these files; `scripts/check-host.sh` checks a
  server (OS, SELinux or AppArmor, `nginx -t`, PHP version, TLS expiry, `pdo_sqlsrv`, secrets file modes, purge timer).
  Both read `standards/versions.json`. Usage and how to add a check: `scripts/README-check-standard.md`.
- `mcp/server.js`, a read-only stdio MCP server. It answers "what's the rule for X" from these files (`find_rule`,
  `read_standard`, `list_standards`), gives the decision-tree answers and the files that apply for a project
  (`get_decision_path`), hands out the project profile template, pre-filled per organization and shape
  (`get_profile_template`), returns `versions.json` (`get_versions`) and runs `check-standard` (`run_check_standard`).
  These files stay the source of truth; the server only reads them. Install with `npm ci` in `~/github/ai-playbook/mcp`;
  how to register it in Claude Code, Antigravity, LM Studio and other clients: `mcp/README.md`.

## Adapting this to your organization

1. Rewrite `org-a.md` and `org-b.md` (or replace them with one file per organization of yours) with your defaults: app
   shape, server OS, database, sign-in, secrets, backups.
2. Update the tables in "The decision tree" above to match. Keep the table layout: the MCP server reads these tables.
3. Rewrite `identity.md` for your sign-in providers and roles, and `server-baseline.md` for your hosts.
4. Set your pinned versions and server OS in `versions.json`.
5. The organization ids `orga` and `orgb` are also used in `scripts/check-standard.ps1`, `scripts/check-host.sh`,
   `scripts/retrofit-plan.ps1` and `mcp/lib/playbook.js` for organization-specific checks (for example `orgb.*`).
   Rename them there, and in the tests under `scripts/tests/` and `mcp/test/`, then run both test suites.
6. Choose a UI kit: `ui-appearance.md`, "Using your own UI kit".
