# Project setup (for Claude Code)

Follow this when the user asks to start a new project or to set up an existing one for the pipeline. It must work in a fresh session with no memory of earlier ones. Everything you need is in this playbook at `~/github/ai-playbook` (`~` is the home folder on every OS). Run the playbook scripts with PowerShell 7 (`pwsh`) on Windows, macOS and Linux. Read `decisions/tool-roles.md` first.

## Ask first (one message, then proceed)
1. What the project does, in a sentence or two, and who owns it: Personal, or an organization with a standard in `standards/` (the examples are Org A and Org B). For an organization, `standards/README.md` sets the stack: skip question 2, answer its decision tree into `.ai/decisions/project-profile.md` (template `templates/project-profile.md`), follow the standard where it differs from the steps below, and finish its "Starting a new project" list.
2. Stack: `php-api`, `python-api`, `react-ts-client`, `tauri`, or a mix. For PHP: which framework, or plain PHP.
3. Fail-up to a cloud model when the local model is stuck: `claude`, `agy` or off.
4. MCP servers (`decisions/mcp-servers.md`): none, `infrastructure` (Microsoft Learn, AWS Knowledge, Azure pricing, and the Docker MCP Toolkit check), or a pick from the list. Suggest `infrastructure` for cloud, Azure, AWS, Microsoft 365 or cost-estimate work. Suggest `microsoft-learn` alone for a Windows, .NET or Intune app. Suggest none for an app with neither.
Do not ask about anything the folder or this playbook already answers.

## Check the machine
The machine must already be set up with `checklists/machine-setup.md` (the same steps on Windows, macOS and Linux). Check, from any folder:
- The tools are on PATH: `~/github/ai-playbook/scripts/install.ps1` lists them and reports any that are missing. If one is, stop and finish `checklists/machine-setup.md` first.
- Docker is running: `docker info`.
- GitHub CLI is logged in: `gh auth status`.
- LM Studio is only needed when the local model runs: `http://localhost:1234/v1/models`.
- The host has no real Python or PHP. Everything runs in Docker.
- If a check fails, remediate it with `checklists/live-test.md`, "Remediate a failure" (record, classify as a machine or playbook problem, fix, re-run) before going on.

## New project (empty folder)
1. `git init -b main`. Add a `.gitignore` for the stack (always `.env`, `.env.*`, `!.env.example`, `.aider*`, `!.aider.conf.yml`).
2. Run `~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project folder>` in `pwsh`. It creates `.ai/`, `AGENTS.md`, `CLAUDE.md`, `GEMINI.md` and `.aider.conf.yml`.
3. Build the skeleton, following `stacks/docker.md` and the stack file:
   - `Dockerfile` and `compose.yaml` with pinned tags, a non-root user, ports on `127.0.0.1` and a healthcheck.
   - The test runner and one smoke test that passes.
   - The contract: `api/openapi.yaml` for an API, even if it only has `/health`.
   - A short `README.md`: what it is and how to run and test it.
4. Set `test-cmd` in `.aider.conf.yml` to this project's real test command, after the wrapper script path, with no quotes. Keep it a plain command that reads the same in `cmd` (Windows) and `sh` (macOS, Linux), such as `docker compose run --rm api composer test`: no `%VAR%` or `$VAR`. Run that exact line once and confirm exit code 0.
5. Add a "This project" section to `CLAUDE.md`: spec or contract file, the test command, the baseline result and date, and any files the local model must not be given.
6. If fail-up is wanted, add `escalation.json`: `{ "provider": "claude", "after_failures": 2 }`.
   If MCP servers were chosen, run `~/github/ai-playbook/scripts/add-mcp.ps1 -Target <project folder>` with `-Bundle infrastructure`, `-Servers <names>`, or both. It writes `.mcp.json`. Name the servers in CLAUDE.md, "This project", and tell the user to approve them the first time `claude` starts in the folder.
   Security (`checklists/security.md`): copy `.ai/templates/github/security-scan.yml` to `.github/workflows/security-scan.yml`, run `pwsh .ai/tools/security-scan.ps1` until it passes, and add the command and result to CLAUDE.md, "This project".
7. Commit on `main`. This is the only commit that goes straight to `main`.
8. Ask before creating the GitHub repo. Then: `gh repo create <name> --private --source . --push`.
9. Write task 001 from `templates/TASK.md`, with its tests, on branch `local/001`.

## Existing project
1. Read before changing anything: README, spec, build files, how tests run, any existing `AGENTS.md`, `CLAUDE.md` or `GEMINI.md`.
2. Get a green baseline in Docker and record the command and result. If the project cannot run its tests without secrets or a `.env`, add a test-only runner (own compose file and project name, source mounted read-only, no network, no data volumes).
3. On a branch `setup/ai-pipeline`: run the sync, then steps 4 to 6 above, including the security scan. Fix nothing in the app on this branch: a finding that fails becomes a task (or, if it is a false alarm, a `.security-accepted.json` entry the user approves). The sync does not overwrite existing root files, so merge the pointers into them by hand.
4. Do not change application code in the setup branch.
5. Ask before pushing. Then push and open a pull request with `--body-file`.
6. If the project has little test coverage, the first tasks are tests, written by Claude Code, not the local model.
7. An existing Org A or Org B app: after setup, move it onto the standard with `checklists/retrofit.md`.

## After setup: one task at a time
1. Claude Code writes `.ai/tasks/<id>-<name>.md` and the tests on `local/<id>`. Steps whose order matters are numbered.
2. Local model: `aider --read .ai/tasks/<id>-<name>.md <files the task allows>`, then "Implement the task." Claude Code can run this itself with `--message`, `--yes-always --no-pretty --no-stream`.
3. Claude Code reviews on `refine/<id>`: runs the tests, adds a failing test for each finding, writes `.ai/HANDOFF.md`.
4. Antigravity fixes the findings: `agy --print-timeout 240s "-p=<prompt>"` from the project folder. Do not pass `--mode accept-edits`; headless runs then deny every command.
5. Claude Code checks the fix and the tests, runs `pwsh .ai/tools/security-scan.ps1`, the probe against the app's local container when the change touches pages, routes, sign-in or database code (`pwsh .ai/tools/security-probe.ps1`), and its security review of the diff, then asks before pushing, opening the pull request and merging. A deep audit before a release: `checklists/security.md`, part 4.

## What the local model is for
- Good: one small, well-specified change in one or two short files, with tests written first.
- Not for: work across many files, design decisions, money math, auth, crypto, privacy boundaries, or files over about 250 lines (Aider rewrites the whole file on each edit).
- Its handoff is not trusted. Check every claim against real test output.

## Platform pitfalls
The full list is in `checklists/machine-setup.md`, "Platform notes that have already cost time". The ones that bite during setup:
- Use `pwsh`, never Windows PowerShell 5.1 (BOMs, dropped empty arguments, mangled quotes).
- Pass long text to `gh` and `git` through files (`--body-file`, `-F`), not inline.
- Tools are found on PATH, the same on every OS. If one is missing, fix PATH (`checklists/machine-setup.md`) instead of hard-coding where it is installed.
- Load the local model with a set context length: `lms load qwen/qwen2.5-coder-14b --context-length 16384 -y`.
- `aider --test` run non-interactively only runs the tests; it does not ask the model to fix anything.
