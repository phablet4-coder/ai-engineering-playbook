# Tool roles: who does what

The GitHub repo is the hub. Every tool opens the same local clone. The tools give work to each other through branches and pull requests. No tool communicates with another tool directly.

| Tool | Role | Reads | Branch |
|---|---|---|---|
| Aider with a local model in LM Studio | Scaffolds one task at a time | `.ai/AGENTS.md`, the task file, the files the task may touch | `local/<id>` |
| Antigravity (`agy`) | Refines: finishes stubs, fixes UNSURE items, checks the UI in a browser | `GEMINI.md`, `.ai/HANDOFF.md`, the diff | `refine/<id>` |
| Claude Code | Reviews and secures: code review, security review, merge decision | `CLAUDE.md`, `.ai/HANDOFF.md`, the diff | reviews the PR |
| Docker Desktop | Runs the dev stack and the tests. Hosts MCP servers for all three agents | `compose.yaml` | none |
| GitHub | Source of truth, pull requests, CI | | `main` is protected |

## Flow for one task
1. You or the reviewer writes `.ai/tasks/<id>.md`.
2. The local model builds the task on `local/<id>`. It fills `.ai/HANDOFF.md`. Then it opens a PR.
3. Antigravity refines on `refine/<id>`, a branch from `local/<id>`. It updates HANDOFF.md.
4. Claude Code runs these on the PR: the code review, the security scan (`.ai/tools/security-scan.ps1`), the probe of the app while it runs (`.ai/tools/security-probe.ps1`) and the security review. GitHub Actions runs the same scan. See `checklists/security.md`.
5. When CI is green and the review is clean, you merge. No agent merges to `main`.

## Rules
- Only one agent works on a branch at a time. Pull before you start. Push when you stop.
- Tests run in Docker, so every agent gets the same result.
- The purpose is that a second cloud model reviews the work of the first. Do not let the model that wrote a change approve it.
- The findings of a second model are advice, not authority. Fix what is really wrong. Write down each finding that you dismissed, and the reason.
- Unless you decide to send it, nothing private goes to a cloud model. Use the local model for that work.
- Sensitive code never goes to the local model: money math, auth, the privacy boundary, and schema design. Claude Code or Antigravity writes it, and the other tool reviews it. Each project lists its sensitive files in CLAUDE.md. The local model gets new, small, low-risk modules.

## Running with fewer tools
The three-tool pipeline is the full version. The rules also work with fewer tools, if one condition is true: **the
session that wrote a change never approves it.**

| You use | Who builds | Who reviews | What changes |
|---|---|---|---|
| Claude Code and Antigravity, no local model | Claude Code writes the task, its tests and the code on `local/<id>` | Antigravity reviews and fixes on `refine/<id>`. Claude Code runs the security check | No Aider, LM Studio or `.aider.conf.yml`. Skip the escalation wrapper |
| Claude Code only | One Claude Code session writes the change | A second, fresh Claude Code session reviews the diff and runs `/security-review`. Give it the code, not the conclusion of the first session | Same as above. The security check (`checklists/security.md`) does not change |
| Another agent (Cursor, Copilot, Codex and others) | That agent, which reads `AGENTS.md` and `core/RULES.md` | A different model or a fresh session reviews | Copy the rules into the instructions file of the agent. Before each pull request, run the security scan from `pwsh` |

In every case: tests run in Docker, the security scan runs before every pull request and version build, and a person
merges.

## Failing up: a second opinion for the local model
The local model cannot call another agent itself. The test wrapper does it for the model.

1. After every edit, Aider runs `.ai/tools/test-with-escalation.ps1`. The wrapper runs the tests.
2. When the same tests fail two times in sequence, the wrapper sends the task file, the changed files and the test output to a cloud model.
3. The wrapper adds the diagnosis of the cloud model to the test output. Thus the local model reads it on its next attempt.

The cloud model gives advice only. The local model still makes the change.

Escalation is off by default, because it sends code to the cloud. To enable it for a project, put an `escalation.json` file in the project root:

`{ "provider": "claude", "after_failures": 2 }`

- `provider`: `claude` (Claude Code) or `agy` (Antigravity).
- For one session, set the `AI_ESCALATE` environment variable to `claude`, `agy` or `off`. The variable overrides the file.
- The wrapper never sends files and folders whose names start with a dot, such as `.env`.

## Shared tools through Docker
The Docker MCP Toolkit runs MCP servers in containers behind one gateway. Connect each agent to the gateway one time. Then all the agents get the same tools:
`docker mcp client connect <claude-code | lmstudio | gemini> --global`

If only one project needs a server, such as Microsoft Learn, AWS Knowledge or Azure pricing, put it in the `.mcp.json` of that project instead. See `decisions/mcp-servers.md`.
