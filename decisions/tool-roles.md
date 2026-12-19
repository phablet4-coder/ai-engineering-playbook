# Tool roles: who does what

The GitHub repo is the hub. Every tool opens the same local clone. The tools give work to each other through branches and pull requests. No tool communicates with another tool directly.

| Tool | Role | Reads | Branch |
|---|---|---|---|
| Codex | Reviews risky designs and acceptance tests before implementation | Task draft, project profile, applicable rules and contracts | Reads the task branch |
| Aider with a local model in LM Studio | Scaffolds one task at a time | `.ai/AGENTS.md`, the task file, the files the task may touch | `local/<id>` |
| Antigravity (`agy`) | Refines: finishes stubs, fixes UNSURE items, checks the UI in a browser | `GEMINI.md`, `.ai/HANDOFF.md`, the diff | `refine/<id>` |
| Claude Code | Reviews and secures: code review, security review, merge decision | `CLAUDE.md`, `.ai/HANDOFF.md`, the diff | reviews the PR |
| Docker Desktop | Runs the dev stack and the tests. Hosts shared MCP servers | `compose.yaml` | none |
| GitHub | Source of truth, pull requests, CI | | `main` is protected |

## Flow for one task
1. Claude Code writes `.ai/tasks/<id>-<name>.md` and the acceptance tests on `local/<id>`.
2. For a risky task, Codex reviews the design and acceptance tests before implementation. The task author records the outcome and resolves blockers. See [the design review checklist](../checklists/design-review.md).
3. The local model builds the task on `local/<id>`, completes `.ai/HANDOFF.md`, and hands off through Git.
4. Antigravity refines on `refine/<id>`, a branch from `local/<id>`, and updates the handoff.
5. Claude Code reviews the refined diff and runs all applicable checks in [the security checklist](../checklists/security.md). Record the reviewed commit SHA with the results. If the code changes, repeat the checks on the new commit.
6. With your approval, open the pull request from the checked branch. GitHub Actions repeats the scan. You merge after CI passes and you are satisfied with the review.

## Rules
- Only one agent writes to a branch at a time. Pull before you start. Ask before you push or open a pull request.
- Tests run in Docker, so every agent gets the same result.
- The purpose is that a second cloud model reviews the work of the first. Do not let the model that wrote a change approve it.
- The findings of a second model are advice, not authority. Fix what is really wrong. Write down each finding that you dismissed, and the reason.
- Unless you decide to send it, nothing private goes to a cloud model. Use the local model for that work.
- Sensitive code never goes to the local model: money math, auth, the privacy boundary, and schema design. Claude Code or Antigravity writes it, and the other tool reviews it. Each project lists its sensitive files in CLAUDE.md. The local model gets new, small, low-risk modules.

## Running with fewer tools
The rules also work with fewer tools. The session that wrote the design or change cannot perform its independent review. If Codex is unavailable, use a different model or a fresh session for the design review.

| You use | Who builds | Who reviews | What changes |
|---|---|---|---|
| Claude Code and Antigravity, no local model | Claude Code writes the task, its tests and the code on `local/<id>` | Antigravity reviews and fixes on `refine/<id>`. Claude Code runs the security check | No Aider, LM Studio or `.aider.conf.yml`. Skip the escalation wrapper |
| Claude Code only | One Claude Code session writes the change | A second, fresh Claude Code session reviews the diff and runs `/security-review`. Give it the code, not the conclusion of the first session | Same as above. The security check (`checklists/security.md`) does not change |
| Another implementation agent (Cursor, Copilot and others) | That agent reads `AGENTS.md` and `core/RULES.md` | A different model or a fresh session reviews | Give the agent the shared rules. Follow the security checklist before opening the pull request |

In every case: tests run in Docker, the security scan runs before every pull request and version build, and a person
merges.

## Failing up: a second opinion for the local model
1. After every edit, Aider runs `.ai/tools/test-with-escalation.ps1`. The wrapper returns the test result.
2. If the same tests fail twice in sequence and the `local/<id>` branch has exactly one matching task file, the wrapper asks the owner to review a request for a second opinion.
3. The owner writes a short request for that task. Include only the necessary facts, a sanitized error summary and any approved excerpt. Check the complete text against core rule 18 before sharing it. The wrapper keeps the task, files and test output local.
4. The owner can share the approved request with the selected reviewer and give the advice to the local model. The local model still makes the change.

The reminder is off by default. To enable it, put an `escalation.json` file in the project root:

`{ "provider": "claude", "after_failures": 2 }`

- `provider`: `claude` (Claude Code) or `agy` (Antigravity). The reminder names the selected reviewer.
- `after_failures`: the number of consecutive failures required, at least 2.
- For one session, set the `AI_ESCALATE` environment variable to `claude`, `agy` or `off`. The variable overrides the file.

## Shared tools through Docker
The Docker MCP Toolkit runs MCP servers in containers behind one gateway. Connect each agent to the gateway one time. Then all the agents get the same tools:
`docker mcp client connect <claude-code | lmstudio | gemini> --global`

If only one project needs a server, such as Microsoft Learn, AWS Knowledge or Azure pricing, put it in the `.mcp.json` of that project instead. See `decisions/mcp-servers.md`.
