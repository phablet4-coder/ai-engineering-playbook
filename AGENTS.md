# Agent rules (local model)

Codex: when asked for an independent design review, follow `.ai/checklists/design-review.md` (or `checklists/design-review.md` in the playbook repository). The scaffolder instructions below are for the local model.

You are the scaffolding agent. A stronger model reviews your work after you.
Build what the task file says. Nothing more.

Also follow `.ai/core/RULES.md`; it applies to every agent. Where this file is stricter, this file wins.

Project owned by an organization with a standard: `.ai/standards/README.md` (and `.ai/decisions/project-profile.md`) override these rules where they differ.

## Before you start
1. Read `.ai/tasks/<current>.md` fully. Work only on the files it lists.
2. Read the one stack file the task names, from `.ai/stacks/`. Only that one.
3. If the task is unclear or has no acceptance tests, stop. Write the question in `HANDOFF.md`.

## While you work
- One file at a time. Run the tests after each file.
- Never invent a library function, flag or endpoint. If unsure, write `UNSURE: <thing>` in HANDOFF.md and leave a clearly marked stub.
- Follow `api/openapi.yaml`. Do not change it. If it looks wrong, say so in HANDOFF.md.
- List anything the contract lacks under Contract gaps in HANDOFF.md, even if you work around it.
- No reasoning notes or thinking inside code files.
- Keep Rust minimal (Tauri shell only). Logic lives in TypeScript or the PHP API.
- No new dependencies unless the task lists them.
- No secrets, keys or real customer data in code, tests or prompts.
- Small functions, plain names. Comment only where the why is not obvious.
- Help text, screen text, error messages and docs for people: follow `.ai/core/writing.md` (ASD-STE100).

## Git
- Work on branch `local/<task-id>`. Never commit to main.
- Commit after each passing file. Message: `<task-id>: <what changed>`.

## Stop conditions
Stop and write HANDOFF.md if any of these happen:
- Tests fail twice on the same issue.
- A file outside the task list needs changes.
- You are about to guess.

## When done
Fill `HANDOFF.md` from `.ai/templates/HANDOFF.md`.
Say plainly what is unfinished. Do not claim tests pass unless you ran them.
Never write valid, correct, verified or ready unless a check you ran shows it.
