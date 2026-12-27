# Project setup (for Claude Code)

Use this procedure when the user asks you to start a new project. Also use it when the user asks you to prepare an existing project for the pipeline. It must work in a new session that has no memory of earlier sessions. All the information that you need is in this playbook at `~/github/ai-playbook` (`~` is the home folder on every OS). Run the playbook scripts with PowerShell 7 (`pwsh`) on Windows, macOS and Linux. Read `decisions/tool-roles.md` first.

## Ask first (one message, then proceed)
1. Ask what the project does, in one or two sentences. Ask who owns it: Personal, or an organization with a standard in `standards/` (the examples are Org A and Org B). For an organization, `standards/README.md` sets the stack. Do not ask question 2. Write the answers to its decision tree into `.ai/decisions/project-profile.md` (template `templates/project-profile.md`). Where the standard is different from the steps below, follow the standard. Complete its "Starting a new project" list.
2. Stack: `php-api`, `python-api`, `react-ts-client`, `tauri`, or a mix. For PHP: which framework, or plain PHP.
3. Fail-up to a cloud model when the local model cannot continue: `claude`, `agy` or off.
4. MCP servers (`decisions/mcp-servers.md`): none, `infrastructure` (Microsoft Learn, AWS Knowledge, Azure pricing, and the Docker MCP Toolkit check), or a selection from the list. For cloud, Azure, AWS, Microsoft 365 or cost-estimate work, recommend `infrastructure`. For a Windows, .NET or Intune app, recommend only `microsoft-learn`. For an app with none of these, recommend none.

Do not ask about a subject if the folder or this playbook already gives the answer.

## Check the machine
The machine must already be prepared with `checklists/machine-setup.md` (the same steps on Windows, macOS and Linux). Do these checks from any folder:
- The tools are on PATH: `~/github/ai-playbook/scripts/install.ps1` shows them and tells you which tools are missing. If a tool is missing, stop. Complete `checklists/machine-setup.md` first.
- Docker is running: `docker info`.
- GitHub CLI is signed in: `gh auth status`.
- LM Studio is necessary only when the local model runs: `http://localhost:1234/v1/models`.
- The host has no real Python or PHP. All the software runs in Docker.
- If a check fails, repair it with `checklists/live-test.md`, "Remediate a failure", before you continue. That procedure is: record, classify as a machine or playbook problem, repair, run again.

Two subjects are optional: a shared location for installers, and CI on your own machines
([optional setups](../decisions/optional-setups.md)). Do not ask about them and do not set them up, unless the user asks.

## New project (empty folder)
1. Run `git init -b main`. Add a `.gitignore` for the stack (always `.env`, `.env.*`, `!.env.example`, `.aider*`, `!.aider.conf.yml`).
2. Run `~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project folder>` in `pwsh`. It makes `.ai/`, `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` and `.aider.conf.yml`.
3. Make the skeleton. Follow `stacks/docker.md` and the stack file:
   - `Dockerfile` and `compose.yaml` with pinned tags, a non-root user, ports on `127.0.0.1` and a healthcheck.
   - The test runner and one smoke test that passes.
   - The contract: `api/openapi.yaml` for an API, also if it has only `/health`.
   - A short `README.md`: what the project is, and how to run and test it.
4. Set `test-cmd` in `.aider.conf.yml` to the real test command of this project. Put it after the wrapper script path, with no quotes. Keep it a plain command that is the same in `cmd` (Windows) and `sh` (macOS, Linux), for example `docker compose run --rm api composer test`. Do not use `%VAR%` or `$VAR`. Run that exact line one time. Make sure that the exit code is 0.
5. Add a "This project" section to `CLAUDE.md`. Put in it the spec or contract file, the test command, the baseline result and date, and the files that you must not give to the local model.
6. If the user wants a reminder after repeated failures, add `escalation.json` with `{ "provider": "claude", "after_failures": 2 }`. The owner reviews the request before sharing it.
   If the user selected MCP servers, run `~/github/ai-playbook/scripts/add-mcp.ps1 -Target <project folder>` with `-Bundle infrastructure`, `-Servers <names>`, or both. It writes `.mcp.json`. Write the names of the servers in CLAUDE.md, "This project". Tell the user to approve them the first time that `claude` starts in the folder.
   Security (`checklists/security.md`): copy `.ai/templates/github/security-scan.yml` to `.github/workflows/security-scan.yml`. Run `pwsh .ai/tools/security-scan.ps1` until it passes. Add the command and the result to CLAUDE.md, "This project".
7. Commit on `main`. This is the only commit that goes directly to `main`.
8. Before you make the GitHub repo, ask the user. Then run `gh repo create <name> --private --source . --push`.
9. Write task 001 from `templates/TASK.md`, with its tests, on branch `local/001`.

## Existing project
1. Before you change anything, read these: README, spec, build files, how tests run, and each existing `AGENTS.md`, `CLAUDE.md` or `GEMINI.md`.
2. Get a green baseline in Docker. Record the command and the result. If the project cannot run its tests without secrets or a `.env`, add a test-only runner. That runner has its own compose file and project name, the source mounted read-only, no network and no data volumes.
3. On a branch `setup/ai-pipeline`, run the sync. Then do steps 4 to 6 above, with the security scan. Do not repair anything in the app on this branch. A finding that fails becomes a task. If it is a false alarm, it becomes a `.security-accepted.json` entry that the user approves. The sync does not overwrite existing root files. Thus, merge the pointers into them manually.
4. Do not change application code in the setup branch.
5. Before you push, ask the user. Then push and open a pull request with `--body-file`.
6. If the project has little test coverage, the first tasks are tests. Claude Code writes them, not the local model.
7. An existing Org A or Org B app: after setup, move it to the standard with `checklists/retrofit.md`.

## After setup: one task at a time
1. Claude Code writes `.ai/tasks/<id>-<name>.md` and the tests on `local/<id>`. Steps whose order is important have numbers.
2. For a risky task, Codex reviews the design and acceptance tests. Resolve blockers before implementation. See the [design review checklist](design-review.md).
3. Local model: run `aider --read .ai/tasks/<id>-<name>.md <files the task allows>`, then "Implement the task." Claude Code can run this itself with `--message`, `--yes-always --no-pretty --no-stream`. The local model completes `.ai/HANDOFF.md` and hands off its branch.
4. Antigravity refines the change on `refine/<id>` and updates the handoff.
5. Claude Code completes the applicable [security checks](security.md) on the refined commit and records the commit SHA with the results. It asks for approval before pushing or opening a pull request. The owner merges after CI passes.

## What the local model is for
- Good: one small change with a clear specification, in one or two short files, with tests written first.
- Not for: work across many files, design decisions, money calculations, auth, crypto, privacy boundaries, or files of more than approximately 250 lines (Aider writes the full file again for each edit).
- Do not trust its handoff. Compare each claim with real test output.

## Platform pitfalls
The full list is in `checklists/machine-setup.md`, "Platform notes that have already cost time". These items cause problems during setup:
- Use `pwsh`, never Windows PowerShell 5.1 (BOMs, empty arguments removed, quotes damaged).
- Send long text to `gh` and `git` through files (`--body-file`, `-F`), not inline.
- The system finds tools on PATH, the same on every OS. If a tool is missing, repair PATH (`checklists/machine-setup.md`). Do not hard-code the install location.
- Load the local model with a set context length: `lms load qwen/qwen2.5-coder-14b --context-length 16384 -y`.
- When `aider --test` runs non-interactively, it only runs the tests. It does not tell the model to repair anything.
