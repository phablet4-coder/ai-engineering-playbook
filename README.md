# Passing the AI Baton

This playbook has rules, templates, checklists and scripts. With it, many AI models can work on the same project and
not interfere with each other. It works like a relay race: each tool runs one leg. Then it gives the baton cleanly to
the next tool through Git branches and `.ai/HANDOFF.md`. The roles are:
- A local model (LM Studio, 16B or smaller, controlled by Aider) makes the scaffold.
- Antigravity refines.
- Claude Code writes the tasks and tests, and reviews the work.
- Codex reviews risky designs and acceptance tests before implementation.

The model that wrote a change never approves it. Docker runs all the software, and GitHub is the hub. Each pull
request and each version build must first pass a security check. Refer to `decisions/tool-roles.md` to see which tool
does which work.

Changes: [release notes](RELEASE-NOTES.md). MIT licensed: refer to `LICENSE`.

## Move to another laptop

Read the [project handoff](decisions/local-ai-handoff.md) for what was implemented,
completed validation, model results and remaining limits. Use the
[LM Studio performance guide](decisions/lm-studio-performance.md) for initial settings
on the next machine. The [8K comparison](benchmarks/windows-8k-comparison.md) records
Qwen, Granite and Phi on the same three coding exercises.

## Choose a model for your laptop
Follow the [local model guide](decisions/local-model-strategy.md) to inspect RAM and VRAM, compare installed models,
set the Aider model and measure accepted tasks per hour. Use the [llmfit and Aider benchmark guide](decisions/external-benchmarks.md) for hardware estimates and upstream coding exercises. The existing 14B setup remains available.

## Requirements
- **PowerShell 7 (`pwsh`)** on every OS. All scripts are PowerShell 7. Thus they operate the same on Windows, macOS and
  Linux. On macOS: `brew install powershell`. Linux: the Microsoft install page for your distribution. Windows: the
  "PowerShell 7" app, never Windows PowerShell 5.1.
- **Docker**, **Git** and the **GitHub CLI** (`gh`). The security tools run in Docker. Their images use approximately
  4.5 GB of disk. Each image downloads the first time that its tool runs.
- The AI tools that you use: Claude Code, and optionally Codex, Antigravity, and Aider with LM Studio. You do not need all of them.
  Refer to "Running with fewer tools" in `decisions/tool-roles.md`.

The full list, with install commands for each OS, is in `checklists/machine-setup.md`.

## Adopt it at your own level

You do not have to use all of it. Each level works without the next level.

### Level 1: the rules and templates (no setup)
Copy the parts that you want into your own repo or into the instructions for your agents:
- `core/RULES.md`: 22 rules for every agent (checks, reviews, secrets, shipping, writing).
- `core/writing.md`: the writing standard, ASD-STE100 Simplified Technical English, for every document that people read.
- `templates/TASK.md` and `templates/HANDOFF.md`: the task file that an agent builds from, and the handoff that it
  completes.
- `AGENTS.md`: short rules for a small local model. The rules give stop conditions, so that the model does not guess.
- `skills/`: code audit, doc drift, deploy status, status tracker.
- `checklists/done.md`: the definition of done.

### Level 2: the security gate (any repo, Docker and `pwsh`)
1. Copy `tools/security-scan.ps1`, `tools/security-common.ps1` and `tools/security-probe.ps1` into one folder of a repo.
2. Copy `templates/github/security-scan.yml` to `.github/workflows/`.
3. Make sure that Docker is running. Then run this command from the repo folder:

```powershell
pwsh ./security-scan.ps1 -Path .
```

The scan runs these tools in Docker images pinned by digest:
- gitleaks (secrets in all git history)
- osv-scanner (vulnerable packages)
- semgrep (unsafe code)

It also does its own check of database code. This check finds SQL that runs from strings built with values, grants that
are too broad, and queries joined from strings in PHP and Python. The scan exits 0 only when no check fails. Put false
alarms in `.security-accepted.json`, with the approval of a person and a review date. The CI workflow runs the scan on
each pull request, on each push to `main` and one time each week. For more information, refer to
`checklists/security.md`. (In a project prepared at level 3, the scripts are in `.ai/tools/`.)

Then test the app while it runs. Start it in its local Docker container. Then point the probe at it:

```powershell
pwsh ./security-probe.ps1 -Target http://web:80 -Network myapp_default -Paths /login.php
```

The probe runs OWASP ZAP. By default, ZAP does a passive crawl. Active attacks and an OpenAPI scan run only on request.
The probe also checks cookie flags, and it checks error pages for database errors and stack traces. It tests only a
local container: `localhost`, or a container on the Docker network that you name.

### Level 3: the full pipeline
Clone the playbook and install it. Then prepare projects through it.

```powershell
New-Item -ItemType Directory -Force ~/github | Out-Null
Set-Location ~/github
gh repo clone phablet4-coder/ai-engineering-playbook ai-playbook
pwsh ~/github/ai-playbook/scripts/install.ps1 -RegisterMcp -SecurityAudit
```

**Clone it into `~/github/ai-playbook`**. The name of the repository on GitHub is not important. The installer, the
docs, the global `CLAUDE.md` and the `/new-project` command all use that path. Thus all machines stay the same. If the
clone is in a different location, the installer stops and shows a message.

`install.ps1` does these tasks:
- It copies `home/` into `~/.claude/` (a global `CLAUDE.md` and the `/new-project` command).
- It shows the tools that are missing.
- It registers the MCP server of the playbook (`-RegisterMcp`).
- It installs the Cloudflare security-audit skill at a pinned commit (`-SecurityAudit`).

Read `home/CLAUDE.md` before you run the installer. It is written in your voice, to Claude Code. Edit it so that it
agrees with how you work. On macOS and Linux, `scripts/bootstrap.sh` can do the first steps in bash. Then run
`checklists/live-test.md` to check the machine. After a `git pull`, run `install.ps1` again.

Then, in a project:
1. Open Claude Code in the project folder and type `/new-project` (or say "set this up"). It follows
   `checklists/project-setup.md`. To do it manually, run
   `pwsh ~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project path>`. This script copies the playbook into
   `.ai/`. If the short `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` and `.aider.conf.yml` files are missing, it makes them.
2. Claude Code writes `.ai/tasks/001-name.md` from `templates/TASK.md`, with its tests.
3. For a risky task, Codex reviews the design and acceptance tests. Claude Code records the outcome and resolves blockers before implementation. See the [design review checklist](checklists/design-review.md).
4. The local model builds it from the project folder: `aider --read .ai/tasks/001-name.md <files the task may touch>`.
   It works on `local/001` and completes `.ai/HANDOFF.md`.
5. Antigravity refines on `refine/001` and updates the handoff.
6. Claude Code completes the [security checklist](checklists/security.md) on the refined commit before opening a pull request with your approval. You merge after CI passes.

Optional, and never necessary: a shared location for your installers if you work on more than one device, and CI on your
own machines as an alternative to GitHub Actions. Refer to [optional setups](decisions/optional-setups.md).

For an existing project, sync first to get the checklist. Add this line to its root `AGENTS.md`:

> Codex: you review designs before implementation. Follow .ai/checklists/design-review.md.

Organization standards (optional): `standards/` has two example organizations, a decision tree, and the checkers
`scripts/check-standard.ps1` and `scripts/check-host.sh`. A project owned by "Personal" runs only the general checks.
To add your organization, refer to `standards/README.md`, "Adapting this to your organization".

### Organization playbooks
To keep organizations separate, give each one its own private playbook built on this one. For example,
`pwsh ~/github/ai-playbook/scripts/new-org-playbook.ps1 -Id acme -Name 'Acme Schools'` makes
`~/github/ai-playbook-acme`, with this playbook as its `upstream`. It has only the standards and checks of that
organization (under `org/`), never those of a different organization. It gets changes from here with
`scripts/update-from-base.ps1`. One machine can have many playbooks next to each other. Each project names its
playbook in `.ai/PLAYBOOK_NAME`. For more information, refer to `templates/org/README.md`.

## Keep it small
`AGENTS.md` loads on each turn and uses context. Keep it below approximately 1,500 tokens.
Stack files load only when necessary. For a new set of rules, add a stack file. Do not make AGENTS.md longer for it.

## Layout
- `core/` rules that every agent follows in every project (`core/RULES.md`). Also the writing standard (ASD-STE100), the engineering, web security, UI and AI-feature guides, and a Claude Code settings baseline
- `AGENTS.md` rules for the local model that always load
- `decisions/` how to select Tauri or web, which tool has which role, which MCP servers a project can use (`mcp-servers.md`), and optional setups (`optional-setups.md`)
- `stacks/` one file for each stack: Docker, PHP API, Python API, React + TypeScript client, Tauri
- `standards/` organization standards: two examples, Org A and Org B, that you replace with your own (`standards/README.md`)
- `skills/` procedures that you can use again: code audit, doc drift, deploy status, status tracker
- `agents/` the reviewer agent template
- `templates/org/` the starter kit for an organization playbook (`templates/org/README.md`)
- `templates/` TASK and HANDOFF, CLAUDE.md and GEMINI.md, the standard docs (CURRENT-STATUS, decisions, history), the project profile, `exception.md` (one file for each approved exception to an organization standard), and the GitHub security workflow
- `home/` the files that `scripts/install.ps1` copies into `~/.claude/` on every machine: the global `CLAUDE.md` and the `/new-project` command. The sync script does not copy them into projects
- `checklists/` these checklists:
  - machine setup for Windows, macOS and Linux (`machine-setup.md`)
  - the live test that shows that a machine works (`live-test.md`)
  - project setup
  - security checks (`security.md`: the scan, the probe of the app while it runs, the review and the deep audit, and what each one needs)
  - definition of done
  - the release checklist for projects under an organization standard (`release.md`)
  - `retrofit.md`, which moves an existing app to a standard
- `tools/` scripts that run in a project: the security scan, the probe of an app that runs in its local container, and the test wrapper that asks a cloud model for a second opinion
- `scripts/` PowerShell 7 scripts that operate the same on Windows, macOS and Linux. The sync script does not copy them into projects. The scripts are:
  - `install.ps1` (machine setup)
  - `bootstrap.sh` (a new macOS or Linux machine)
  - sync
  - `add-mcp.ps1` (the MCP servers of a project)
  - `check-standard.ps1` and `check-host.sh`, the release checkers
  - `retrofit-plan.ps1`, which changes a `check-standard` run into a retrofit plan (`scripts/README-check-standard.md`; tests in `scripts/tests/`)
  - `new-org-playbook.ps1` and `update-from-base.ps1` for organization playbooks
- `mcp/` the playbook MCP server. It is a read-only server. Any MCP client can ask it for the rule on X, the decision path of a project, the project profile template, a `check-standard` run or a retrofit plan (`mcp/README.md`). It runs from this clone. The sync script does not copy it into projects

## Before first use
- If you use the PHP API stack, set the PHP framework in `stacks/php-api.md` (the default is plain PHP).
- Put your real lint and test commands in the `CLAUDE.md` of each project, "This project" (`/new-project` asks for them).
