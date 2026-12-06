# Passing the AI Baton

A relay-style playbook of rules, templates, checklists and scripts that lets multiple AI models work on the same project
without stepping on each other. Like a relay race, each tool runs one leg and passes the baton cleanly through Git
branches and `.ai/HANDOFF.md`: a local model (LM Studio, 16B or smaller, driven by Aider) scaffolds, Antigravity
refines, and Claude Code writes the tasks and tests and reviews the work. The model that wrote a change never approves
it, Docker runs everything, GitHub is the hub, and every pull request and version build passes a security check first.
See `decisions/tool-roles.md` for who does what.

MIT licensed: see `LICENSE`.

## Requirements
- **PowerShell 7 (`pwsh`)** on every OS. Every script is PowerShell 7, so it behaves the same on Windows, macOS and
  Linux. On macOS: `brew install powershell`. Linux: Microsoft's install page for your distribution. Windows: the
  "PowerShell 7" app, never Windows PowerShell 5.1.
- **Docker**, **Git** and the **GitHub CLI** (`gh`). The security tools run in Docker: their images take about 4.5 GB of
  disk, downloaded the first time each one runs.
- The AI tools you use: Claude Code, and optionally Antigravity, Aider with LM Studio. You don't need all of them: see
  "Running with fewer tools" in `decisions/tool-roles.md`.

The full list, with install commands for each OS: `checklists/machine-setup.md`.

## Adopt it at your own level

You don't have to take all of it. Each level works without the next.

### Level 1: the rules and templates (no setup)
Copy what you want into your own repo or your agents' instructions:
- `core/RULES.md`: 22 rules for every agent (checks, reviews, secrets, shipping, writing).
- `core/writing.md`: the writing standard, ASD-STE100 Simplified Technical English, for every document people read.
- `templates/TASK.md` and `templates/HANDOFF.md`: the task file an agent builds from, and the handoff it fills in.
- `AGENTS.md`: short rules for a small local model, with stop conditions instead of guessing.
- `skills/`: code audit, doc drift, deploy status, status tracker.
- `checklists/done.md`: the definition of done.

### Level 2: the security gate (any repo, Docker and `pwsh`)
Copy `tools/security-scan.ps1`, `tools/security-common.ps1` and `tools/security-probe.ps1` into one folder of a repo,
and `templates/github/security-scan.yml` to `.github/workflows/`. From the
repo folder, with Docker running:

```powershell
pwsh ./security-scan.ps1 -Path .
```

It runs gitleaks (secrets in all git history), osv-scanner (vulnerable packages) and semgrep (unsafe code) in Docker
images pinned by digest, plus its own check of database code (SQL run from strings built with values, over-broad
grants, queries joined from strings in PHP and Python), and exits 0 only when nothing fails. False alarms go in `.security-accepted.json`, approved by a person,
with a review date. The CI workflow runs it on every pull request, every push to `main` and weekly. Details:
`checklists/security.md`. (In a project set up at level 3, the scripts live in `.ai/tools/`.)

Then test the running app. Start it in its local Docker container and point the probe at it:

```powershell
pwsh ./security-probe.ps1 -Target http://web:80 -Network myapp_default -Paths /login.php
```

It runs OWASP ZAP (a passive crawl by default; active attacks and an OpenAPI scan on request) and checks cookie flags
and error pages for database errors and stack traces. It only tests a local container: `localhost`, or a container on
the Docker network you name.

### Level 3: the full pipeline
Clone the playbook, install it, and set projects up through it.

```powershell
New-Item -ItemType Directory -Force ~/github | Out-Null
Set-Location ~/github
gh repo clone phablet4-coder/ai-engineering-playbook ai-playbook
pwsh ~/github/ai-playbook/scripts/install.ps1 -RegisterMcp -SecurityAudit
```

**Clone it into `~/github/ai-playbook`**, whatever the repository is called on GitHub. The installer, the docs, the
global `CLAUDE.md` and the `/new-project` command all use that path, which keeps every machine the same. The installer
stops with a message if the clone is elsewhere.

`install.ps1` copies `home/` into `~/.claude/` (a global `CLAUDE.md` and the `/new-project` command), lists missing
tools, registers the playbook's MCP server (`-RegisterMcp`) and installs Cloudflare's security-audit skill at a pinned
commit (`-SecurityAudit`). Read `home/CLAUDE.md` before you run it: it's written in your voice, to Claude Code, and you
should edit it to match how you work. On macOS and Linux, `scripts/bootstrap.sh` can do the first steps in bash. Then
run `checklists/live-test.md` to check the machine. After a `git pull`, run `install.ps1` again.

Then, in a project:
1. Open Claude Code in the project folder and type `/new-project` (or say "set this up"). It follows
   `checklists/project-setup.md`. Manually: `pwsh ~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project path>`
   copies the playbook into `.ai/` and creates short `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` and `.aider.conf.yml`
   files if they're missing.
2. Claude Code writes `.ai/tasks/001-name.md` from `templates/TASK.md`, with its tests.
3. The local model builds it from the project folder: `aider --read .ai/tasks/001-name.md <files the task may touch>`.
   It works on `local/001` and fills `.ai/HANDOFF.md`.
4. Antigravity refines on `refine/001` and updates the handoff.
5. Claude Code runs the code review, the security scan and the security review. You merge.

Organization standards (optional): `standards/` holds two example organizations, a decision tree, and the checkers
`scripts/check-standard.ps1` and `scripts/check-host.sh`. A project owned by "Personal" runs the general checks only.
To add your organization: `standards/README.md`, "Adapting this to your organization".

### Organization playbooks
To keep organizations apart, give each one its own private playbook built on this one:
`pwsh ~/github/ai-playbook/scripts/new-org-playbook.ps1 -Id acme -Name 'Acme Schools'` makes
`~/github/ai-playbook-acme`, with this playbook as its `upstream`. It holds only that organization's standards and
checks (under `org/`), never another's, and pulls changes from here with `scripts/update-from-base.ps1`. Several
playbooks sit side by side on one machine; each project names its own in `.ai/PLAYBOOK_NAME`. How it works:
`templates/org/README.md`.

## Keep it small
`AGENTS.md` loads every turn and costs context. Keep it under about 1,500 tokens.
Stack files load on demand. Add new ones instead of growing AGENTS.md.

## Layout
- `core/` rules every agent follows in every project (`core/RULES.md`), plus the writing standard (ASD-STE100), engineering, web security, UI and AI-feature guides and a Claude Code settings baseline
- `AGENTS.md` always-loaded rules for the local model
- `decisions/` how to choose Tauri vs web, which tool plays which role, and which MCP servers a project can use (`mcp-servers.md`)
- `stacks/` one file per stack: Docker, PHP API, Python API, React + TypeScript client, Tauri
- `standards/` organization standards: two examples, Org A and Org B, to replace with your own (`standards/README.md`)
- `skills/` reusable procedures: code audit, doc drift, deploy status, status tracker
- `agents/` the reviewer agent template
- `templates/org/` the starter kit for an organization playbook (`templates/org/README.md`)
- `templates/` TASK and HANDOFF, CLAUDE.md and GEMINI.md, the standard docs (CURRENT-STATUS, decisions, history), the project profile, `exception.md` (one file per approved exception to an organization standard), and the GitHub security workflow
- `home/` the files `scripts/install.ps1` copies into `~/.claude/` on every machine: the global `CLAUDE.md` and the `/new-project` command. Not copied into projects
- `checklists/` machine setup for Windows, macOS and Linux (`machine-setup.md`) and the live test that proves a machine works (`live-test.md`), project setup, security checks (`security.md`: the scan, the probe of the running app, the review and the deep audit, and what each needs), definition of done, the release checklist for projects under an organization standard (`release.md`), and `retrofit.md`, which moves an existing app onto a standard
- `tools/` scripts that run inside a project: the security scan, the probe of a running app in its local container, and the test wrapper that asks a cloud model for a second opinion
- `scripts/` PowerShell 7 scripts that run the same on Windows, macOS and Linux: `install.ps1` (machine setup), `bootstrap.sh` (a new macOS or Linux machine), sync, `add-mcp.ps1` (a project's MCP servers), plus `check-standard.ps1` and `check-host.sh`, the release checkers, and `retrofit-plan.ps1`, which turns a `check-standard` run into a retrofit plan (`scripts/README-check-standard.md`; tests in `scripts/tests/`), and `new-org-playbook.ps1` and `update-from-base.ps1` for organization playbooks. Not copied into projects
- `mcp/` the playbook MCP server: a read-only server any MCP client can ask for the rule on X, a project's decision path, the project profile template, a `check-standard` run or a retrofit plan (`mcp/README.md`). Runs from this clone; not copied into projects

## Before first use
- Set the PHP framework in `stacks/php-api.md` if you use that stack (the default is plain PHP).
- Put your real lint and test commands in each project's `CLAUDE.md`, "This project" (`/new-project` asks for them).
