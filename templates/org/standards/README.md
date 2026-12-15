# My Org standard

This is the standard that each My Org app follows. It is a layer above the core rules (`core/RULES.md`) and the generic
stack files. If this standard and those files are different, this standard has priority. New projects follow it from
the start. Existing projects change to it through `checklists/retrofit.md`.

## The decision tree

Answer these questions in this order at the start of each project. `/new-project` asks them and writes the answers to
`.ai/decisions/project-profile.md` (template: `templates/project-profile.md`). Keep the table layout of each step. The
MCP server reads these tables.

### 1. Which organization owns it?

| Organization | Default app shape | Read |
|---|---|---|
| My Org | Web | [`org.md`](org.md) |

Any other shape must have a written exception (see "Exceptions" below).

### 2. What shape is the app?

| Shape | When | Read |
|---|---|---|
| Web only | The default | REPLACE: the file with the web stack and rules |

### 3. Does it need sign-in, and through what?

An app is **protected** if people must sign in to use it, and **public** if they do not sign in.

| Organization | Protected apps sign in through | Read |
|---|---|---|
| My Org | REPLACE: the sign-in provider | REPLACE: the file with the sign-in rules |

### 4. Which UI kit?

| App part | UI kit | Read |
|---|---|---|
| Web site | REPLACE: the UI kit | REPLACE: the file with the UI rules |

### 5. Servers

REPLACE: the server baseline (OS, web server, database, secrets) and the file that has it.

## Exceptions

To depart from a rule here, you must have a written decision in the `.ai/decisions/` folder of the project. The owner
must approve the decision before anyone writes code (`templates/exception.md`).

## Quarterly version review

Each quarter, compare each pinned version in [`versions.json`](versions.json) with the current version. Decide which
versions change. Then update the file and its `reviewed` date.
