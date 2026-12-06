# Tool roles: who does what

The GitHub repo is the hub. Every tool opens the same local clone and hands work over through branches and pull requests. No tool talks to another directly.

| Tool | Role | Reads | Branch |
|---|---|---|---|
| Aider with a local model in LM Studio | Scaffolds one task at a time | `.ai/AGENTS.md`, the task file, the files the task may touch | `local/<id>` |
| Antigravity (`agy`) | Refines: finishes stubs, fixes UNSURE items, checks the UI in a browser | `GEMINI.md`, `.ai/HANDOFF.md`, the diff | `refine/<id>` |
| Claude Code | Reviews and secures: code review, security review, merge decision | `CLAUDE.md`, `.ai/HANDOFF.md`, the diff | reviews the PR |
| Docker Desktop | Runs the dev stack and the tests. Hosts MCP servers for all three agents | `compose.yaml` | none |
| GitHub | Source of truth, pull requests, CI | | `main` is protected |

## Flow for one task
1. You or the reviewer writes `.ai/tasks/<id>.md`.
2. The local model builds it on `local/<id>`, fills `.ai/HANDOFF.md` and opens a PR.
3. Antigravity refines on `refine/<id>`, branched from `local/<id>`, and updates HANDOFF.md.
4. Claude Code runs the code review, the security scan (`.ai/tools/security-scan.ps1`), the probe of the running app (`.ai/tools/security-probe.ps1`) and the security review on the PR. GitHub Actions runs the same scan. See `checklists/security.md`.
5. CI is green and the review is clean, then you merge. No agent merges to `main`.

## Rules
- One agent works on a branch at a time. Pull before you start, push when you stop.
- Tests run in Docker, so every agent gets the same result.
- A second cloud model reviewing the first is the point. Do not let the model that wrote a change approve it.
- A second model's findings are advice, not authority. Fix what is actually wrong and write down what you dismissed and why.
- Nothing private goes to a cloud model unless you chose to send it. Use the local model for that work.
- Sensitive code never goes to the local model: money math, auth, the privacy boundary, and schema design. Claude Code or Antigravity writes it and the other reviews it. Each project lists its sensitive files in CLAUDE.md. The local model gets new, small, low-risk modules.

## Running with fewer tools
The three-tool pipeline is the full version. The rules still work with fewer tools, as long as one thing holds: **the
session that wrote a change never approves it.**

| You use | Who builds | Who reviews | What changes |
|---|---|---|---|
| Claude Code and Antigravity, no local model | Claude Code writes the task, its tests and the code on `local/<id>` | Antigravity reviews and fixes on `refine/<id>`; Claude Code runs the security check | No Aider, LM Studio or `.aider.conf.yml`. Skip the escalation wrapper |
| Claude Code only | One Claude Code session writes the change | A second, fresh Claude Code session reviews the diff and runs `/security-review`, given the code, not the first session's conclusion | Same as above. The security check (`checklists/security.md`) is unchanged |
| Another agent (Cursor, Copilot, Codex and others) | That agent, reading `AGENTS.md` and `core/RULES.md` | A different model or a fresh session reviews | Copy the rules into the agent's own instructions file. Run the security scan from `pwsh` before each pull request |

In every case: tests run in Docker, the security scan runs before every pull request and version build, and a person
merges.

## Failing up: a second opinion for the local model
The local model cannot call another agent by itself. The test wrapper does it for the model.

1. Aider runs `.ai/tools/test-with-escalation.ps1` after every edit. The wrapper runs the tests.
2. When the same tests fail twice in a row, the wrapper sends the task file, the changed files and the test output to a cloud model.
3. The cloud model's diagnosis is added to the test output, so the local model reads it on its next attempt.

The cloud model gives advice only. The local model still makes the change.

Escalation is off by default, because it sends code to the cloud. Turn it on per project with an `escalation.json` in the project root:

`{ "provider": "claude", "after_failures": 2 }`

- `provider`: `claude` (Claude Code) or `agy` (Antigravity).
- For one session, set the `AI_ESCALATE` environment variable to `claude`, `agy` or `off`. It overrides the file.
- Files and folders whose names start with a dot, such as `.env`, are never sent.

## Shared tools through Docker
The Docker MCP Toolkit runs MCP servers in containers behind one gateway. Connect each agent to the gateway once and they all get the same tools:
`docker mcp client connect <claude-code | lmstudio | gemini> --global`

Servers a single project needs, such as Microsoft Learn, AWS Knowledge or Azure pricing, go in that project's `.mcp.json` instead: `decisions/mcp-servers.md`.
