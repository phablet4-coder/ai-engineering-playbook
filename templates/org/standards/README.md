# My Org standard

The standard every My Org app follows. It sits on top of the core rules (`core/RULES.md`) and the generic stack files,
and wins where they differ. New projects follow it from the start; existing projects move onto it through
`checklists/retrofit.md`.

## The decision tree

Answer these in order at the start of every project. `/new-project` asks them and writes the answers to
`.ai/decisions/project-profile.md` (template: `templates/project-profile.md`). Keep each step's table layout: the MCP
server reads these tables.

### 1. Which organization owns it?

| Organization | Default app shape | Read |
|---|---|---|
| My Org | Web | [`org.md`](org.md) |

Any other shape needs a written exception (see "Exceptions" below).

### 2. What shape is the app?

| Shape | When | Read |
|---|---|---|
| Web only | The default | REPLACE: the file with the web stack and rules |

### 3. Does it need sign-in, and through what?

An app is **protected** if people must sign in to use it, and **public** if they don't.

| Organization | Protected apps sign in through | Read |
|---|---|---|
| My Org | REPLACE: the sign-in provider | REPLACE: the file with the sign-in rules |

### 4. Which UI kit?

| App part | UI kit | Read |
|---|---|---|
| Web site | REPLACE: the UI kit | REPLACE: the file with the UI rules |

### 5. Servers

REPLACE: the server baseline (OS, web server, database, secrets) and the file that holds it.

## Exceptions

A departure from any rule here needs a written decision in the project's `.ai/decisions/` folder, approved by the owner
before any code is written (`templates/exception.md`).

## Quarterly version review

Every quarter, check each pinned version in [`versions.json`](versions.json) against what is current, decide what moves,
and update the file and its `reviewed` date.
