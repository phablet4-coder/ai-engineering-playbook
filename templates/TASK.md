# Task <ID>: <short name>

Branch: `local/<ID>`
Stack file: `<tauri | react-ts-client | php-api | python-api | docker>`

## Goal
One or two sentences. What exists when this is done.

## Files you may touch
- path/one
- path/two
Nothing else.

## Interfaces and contract
Endpoints, types or function signatures this task must match.
Point to `api/openapi.yaml` sections by name.
Where the order of checks or steps matters, write them as a numbered list in the order the code must run them. Bullets read as facts, not a sequence, and the local model will not infer the order.

## Acceptance tests
Each one must be testable and pass before you stop.
1. Given ..., when ..., then ...
2. Given ..., when ..., then ...

## Out of scope
Things the agent must not do, even if they look helpful.

## Notes for the reviewer
Known risks, decisions already made, anything the local model should not reopen.

## Independent design review
For a risky task, record the reviewer, date, outcome and how the author resolved the blockers before implementation.
For other tasks, mark this section as not applicable.

## Optional local execution limits
- Role (Code, Fixtures, Summarize or Handoff):
- Risk (Low or Sensitive, with Sensitive excluded from local work):
- Minimum and preferred model size in billions:
- Context budget in tokens:
- File limit and permitted paths as listed above. Stop after two failures on the same issue.
