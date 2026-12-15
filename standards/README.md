# Organization standards

An organization standard is a layer above the core rules (`core/RULES.md`) and the generic stack files. It records the
choices that an organization makes one time for all its apps: app shape, sign-in, UI kit and servers. This folder has
two **example organizations**. Org A makes desktop apps for a school with managed Windows laptops. Org B makes
on-premises web apps behind a portal. The examples give the decision tree, the checkers and the MCP server realistic data to work with.

Replace the examples with your own organizations: see "Adapting this to your organization" below.

New projects follow the standard from the start. Existing projects change to the standard through
[`checklists/retrofit.md`](../checklists/retrofit.md), at the speed that the owner decides. An existing project keeps
its current setup for an item until someone fixes the item or accepts it as an exception.

If these files and the generic playbook (`stacks/`, `decisions/platform-choice.md`, `AGENTS.md`) are different, these
files have priority. If your organization has a reference app, write its name here. If a rule here and the code of that
app are different, find which one is correct. Then correct the other one.

## The decision tree

Answer these questions in this order at the start of each project. `/new-project` asks them and writes the answers to
`.ai/decisions/project-profile.md` (template: `templates/project-profile.md`). Each tool (Claude Code, `agy`, Aider)
reads that profile before it starts work.

### 1. Which organization owns it?

Each project has exactly one owning organization. A project never serves the two organizations.

| Organization | Default app shape | Read |
|---|---|---|
| Org A | Desktop | [`org-a.md`](org-a.md) |
| Org B | Web (PHP) | [`org-b.md`](org-b.md) |

Any other shape (an Org A web-only app, an Org B desktop app) must have a written exception (see "Exceptions" below).

### 2. What shape is the app?

| Shape | When | Read |
|---|---|---|
| Desktop only | Org A default. The app runs on managed Windows laptops | [`shape-desktop.md`](shape-desktop.md) |
| Web only | Org B default | [`shape-web.md`](shape-web.md) |
| Web and desktop | A desktop app that must also have a web side for staff | [`shape-web-desktop.md`](shape-web-desktop.md) |

The web side of an Org A desktop app is for staff only.

### 3. Does it need sign-in, and through what?

An app is **protected** if people must sign in to use it, and **public** if they do not sign in.

| Organization | Protected apps sign in through | Read |
|---|---|---|
| Org A | Entra ID when the app has a registration there; Kanidm only before that | [`identity.md`](identity.md) |
| Org B | The Org B portal: the app is behind it and reads its session | [`identity.md`](identity.md) |

### 4. Which UI kit?

| App part | UI kit | Read |
|---|---|---|
| Web site | Tabler (the default) or your own kit. Write your choice in the profile | [`ui-appearance.md`](ui-appearance.md) |
| Desktop app | Tabler in Tauri, a shared `shared/ui` package, or your own kit. Write your choice in the profile | [`shape-desktop.md`](shape-desktop.md), [`ui-appearance.md`](ui-appearance.md) |

To use a kit that is not Tabler, read [`ui-appearance.md`](ui-appearance.md), "Using your own UI kit".

### 5. Servers

Each web server follows [`server-baseline.md`](server-baseline.md): OS, nginx, the PHP version rule, SQL Server, SELinux
or AppArmor, secrets, and backups and monitoring (Org A only).

## Rules that apply to every project

- **Stack core:** nginx, PHP (version rule in `server-baseline.md`), plain PHP with no framework, Microsoft SQL Server
  with stored procedures only. Desktop apps: Tauri 2, Rust, React and TypeScript.
- **Process:** the AI-assisted workflow, gates and conventions in [`shape-web-desktop.md`](shape-web-desktop.md#ai-assisted-workflow)
  apply to each project, for all shapes.
- **Test before production:** each web app has a test site and a production site. Send changes to the test site first.
- **Check before release:** `check-standard` must pass (no FAIL) before each release. On the dev PC, from any folder, run
  `~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder>`. On each server, run `bash check-host.sh`.
  For what they check, and for the items that people still do by hand, read `scripts/README-check-standard.md` and
  `checklists/release.md`.
- **No real student or staff data** in docs, tests, examples, fixtures or Git.

## Where this overrides the generic playbook

| Generic playbook says | This standard says | Why |
|---|---|---|
| Rust stays thin; logic in TypeScript or PHP (`stacks/tauri.md`, `AGENTS.md`) | Write device-side logic in Rust, in shared crates; keep the UI in React | The agents run as a Windows service with no web view. They read Windows data directly |
| `api/openapi.yaml` and a generated client | One written API contract for each product, with versioned paths and additive changes | The written contract is the source of truth |
| PDO with prepared statements | Stored procedures only, one SQL login for each role | Least privilege in the database itself |
| PHP framework: set per project | Plain PHP, no framework | Small enough for one person to read and review |
| Docker runs every service | Docker for local development only; servers run native packages | The servers are managed as ordinary hosts |
| React 18+ | React 19 | The pinned version |

## Starting a new project

Do `checklists/project-setup.md` first. Then do these steps:

- [ ] Use a feature branch. Never commit app work to the default branch.
- [ ] Complete `.ai/decisions/project-profile.md` (organization, shape, sign-in, UI kit, hosts). Before you write code,
      write all exception decisions and get the approval of the owner.
- [ ] If your organization has a reference app, copy the layout from it.
- [ ] Write `CLAUDE.md` from `templates/CLAUDE.md`, with its "Intentional, don't fix" list. Write `GEMINI.md` from
      `templates/GEMINI.md`. CLAUDE.md is the authority; GEMINI.md repeats only what its role needs.
- [ ] Make the standard docs from `templates/`: `docs/CURRENT-STATUS.md`, `docs/decisions.md` and `docs/history.md`. For
      all that ships, also make `docs/CHANGELOG.md` and `docs/RELEASE-NOTES.md`. Versioning rules: `core/engineering.md`.
- [ ] If minors use the app (Org A), write the student-safety rules.
- [ ] Copy the files of the UI kit into the project (Tabler, the `shared/ui` tokens, or your own kit). Also copy the
      Prettier config.
- [ ] Desktop: configure code signing and the release packaging for your device management tool.
- [ ] Database: make one migration folder, one login for each role, and a test-script file that does a rollback.
- [ ] Protected app: configure sign-in as `identity.md` tells you. At Org A, use Kanidm groups and an oauth2-proxy
      client. At Org B, put the app behind the portal, with per-app roles and full access for admins.
- [ ] Write the data inventory: what the app collects, why, who can read it, and how long the app keeps it.
- [ ] Before you write the first line of code, get an independent design review from a second model.
- [ ] Before the first build, set version 0.1.0. Also before the first build, write its section in the release notes.

## Exceptions

To depart from a rule here, you must have a written decision in the `.ai/decisions/` folder of the project. The owner
must approve the decision **before** anyone writes code. The decision tells which rule it departs from, why, and when
someone will review it. The review is at most one year after the approval.

If `check-standard` reports the departure, write the decision from [`templates/exception.md`](../templates/exception.md)
as `.ai/decisions/exception-<short-name>.md`. Write one file for each exception. Its header lines give these items:

- the check ids that it covers
- its kind: `accepted` (permanent and deliberate) or `later` (fixed at a named event, which an `Until` line gives)
- who approved it, and when
- a review date

While the file is valid and the review date is not in the past, `check-standard` shows the listed FAIL or WARN lines as
ACCEPTED. An ACCEPTED line does not block a release. An existing app collects its exceptions during its retrofit
(`checklists/retrofit.md`).

## Changing the standard

All persons on the team can change these files through a pull request. Tell the owner about each change: mention the
owner in the pull request. A change applies to new projects from the date of its merge.

## Quarterly version review

Each quarter, compare each pinned version (Tauri, Rust, React, PHP, nginx, SQL Server, the UI kit, Kanidm, Node.js)
with the current version. Decide which versions change. Record the result here. Then update
[`versions.json`](versions.json) and its `reviewed` date. That file has the pinned versions, the newest PHP release, the
approved colours and the default Tauri permissions.

`check-standard` and `check-host.sh` read their rules from `versions.json`. Thus the PHP two-versions rule is only as
current as that file.

| Quarter | Reviewed by | Result |
|---|---|---|
| 2026 Q4 | The owner | Baseline set (this standard) |

## The tools built on this folder

- `scripts/check-standard.ps1` checks a project against its profile and these files. `scripts/check-host.sh` checks a
  server (OS, SELinux or AppArmor, `nginx -t`, PHP version, TLS expiry, `pdo_sqlsrv`, secrets file modes, purge timer).
  The two scripts read `standards/versions.json`. For usage, and for how to add a check, read
  `scripts/README-check-standard.md`.
- `mcp/server.js` is a read-only stdio MCP server. It answers "what's the rule for X" from these files (`find_rule`,
  `read_standard`, `list_standards`). It gives the decision-tree answers and the files that apply for a project
  (`get_decision_path`). It gives the project profile template, pre-filled for each organization and shape
  (`get_profile_template`). It returns `versions.json` (`get_versions`) and runs `check-standard` (`run_check_standard`).

  These files stay the source of truth; the server only reads them. To install the server, run `npm ci` in
  `~/github/ai-playbook/mcp`. To register it in Claude Code, Antigravity, LM Studio and other clients, read
  `mcp/README.md`.

## Adapting this to your organization

1. Write `org-a.md` and `org-b.md` again with your defaults: app shape, server OS, database, sign-in, secrets, backups.
   Or replace them with one file for each of your organizations.
2. Update the tables in "The decision tree" above to agree with your organizations. Keep the table layout. The MCP server
   reads these tables.
3. Write `identity.md` again for your sign-in providers and roles. Write `server-baseline.md` again for your hosts.
4. Set your pinned versions and server OS in `versions.json`.
5. `scripts/check-standard.ps1`, `scripts/check-host.sh`, `scripts/retrofit-plan.ps1` and `mcp/lib/playbook.js` also
   use the organization ids `orga` and `orgb` for organization-specific checks (for example `orgb.*`). Change the names
   there, and in the tests under `scripts/tests/` and `mcp/test/`. Then run the two test suites.
6. Choose a UI kit: `ui-appearance.md`, "Using your own UI kit".
