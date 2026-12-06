# Stack: Python API (Docker)

ASSUMED defaults. Edit anything that does not match how you build.

- Python 3.13. Type hints on every function. `from __future__ import annotations` at the top of each module.
- Framework: FastAPI with Pydantic models for request bodies. Do not add another framework.
- Follow the project's spec file (`docs/SPEC.md` or `api/openapi.yaml`). Do not change it. If it looks wrong, say so in HANDOFF.md.
- Money is integer cents. Never use float for money. Never round in the middle of a calculation.
- Database: parameterised SQL only (`?` placeholders). Never build SQL by string formatting.
- Validate all input at the edge. Error responses never echo the caller's input, tokens or request bodies.
- Config from environment variables. Never hardcode secrets, and never print or log them.
- Tests: pytest. One test per acceptance criterion. Tests use the project's fakes, never the network.
- Run tests in Docker with the command the task gives. Do not install packages on the host.
- No new packages unless the task lists them. `requirements.txt` and lock files are off limits otherwise.
- Keep the style of the file you are editing. Do not reformat or reorder code you did not need to change.
