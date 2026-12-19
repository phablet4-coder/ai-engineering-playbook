# Independent design review

Use this checklist before implementation when a task changes schema, sign-in, uploads, update signing, payments, or anything a minor sees. See core rule 2.

## Prepare the review

1. Claude Code drafts the task and acceptance tests. Name the interfaces, data boundaries and files the task can change.
2. Open Codex in a fresh session. Give it the task file, the project profile, the applicable rules and decisions, and the relevant contract. Follow core rule 18 when sharing material. Use synthetic data for examples.
3. Ask the task author to resolve each blocking finding before implementation. Record the reviewer, date, outcome and disposition in the task or its linked decision. If Codex helped draft the design, use a different model or a fresh session that did not write it.

## Codex review instructions

1. Read `.ai/core/RULES.md` and `.ai/decisions/tool-roles.md`. Use the task's project profile to select the applicable organization standard and stack files. In the playbook repository itself, use the paths without the `.ai/` prefix.
2. Check the design against the relevant rules and contracts. Check who can act, what data crosses each boundary, and what happens when an operation fails partway, is retried or must be rolled back. Check the parts that apply to this task.
3. Return each blocking concern, its source, and a concrete acceptance case the author can add. Then list open questions and state whether you found any design blockers.
4. Report findings to the task author. Leave implementation files and the task draft for the author to update. The implementation still goes through the security check and human merge decision.
