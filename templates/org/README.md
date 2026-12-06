# Organization playbooks

An organization playbook is a private copy of this playbook for one organization. It holds that organization's
standards and checks, and nothing about any other organization. Changes that affect everyone are made once, in the base
playbook, and flow down into each organization playbook.

```
the base playbook            core rules, stacks, the security scan and probe, the checkers
   ├── ai-playbook-<org-a>   one organization
   └── ai-playbook-<org-b>   another, with no access to the first
```

## How it stays in step with the base

- The organization playbook is created from the base with `scripts/new-org-playbook.ps1`. Its git history starts from
  the base's, and the base is its `upstream` remote.
- **It only adds files under `org/`**, plus `.github/README.md`: GitHub shows that file on the repository's home page in
  place of the base `README.md`, so put the organization's own setup guide there. It never edits a base file. A
  change the organization needs in a base file is made in the base first, then pulled down. That way a pull from the
  base never conflicts.
- To pull the base's changes: `pwsh <playbook folder>/scripts/update-from-base.ps1`. It merges `upstream/main` into a
  new branch and pushes nothing; you review it and open the pull request.

## What goes in `org/`

| Path | What it holds | Read by |
|---|---|---|
| `org.json` | The organization's id (lower case, used in check ids), its name, how a project profile names it (`profileMatch`, a regular expression; default: the name), its main standard file, its allowed app shapes (`desktop`, `web`, `webdesktop`) and default shape, notes the decision path always adds, and profile defaults (`profileDefaults`, plus `profileDefaultsProtected` and `profileDefaultsPublic`, keyed by the profile's row names) | `check-standard.ps1`, the MCP server |
| `standards/` | The standard: `README.md` (the decision tree; keep its table layout), the main file named in `org.json`, any others (identity, servers, shapes, UI), and `versions.json` | `sync-playbook.ps1` puts this folder in a project's `.ai/standards/` **in place of** the example standards. The checkers and the MCP server read it |
| `checks.ps1` | Checks only this organization has. Ids start with the organization id | `check-standard.ps1` |
| `retrofit.json` | How to fix each of those check ids | `retrofit-plan.ps1` |
| `check-host-org.sh` | The organization's server OS and its own server checks | `check-host.sh` |
| `checklists/`, `templates/`, `stacks/`, `skills/` and other folders | Files that add to, or replace, the base files of the same name in a project's `.ai/` (for example `org/checklists/release.md`, `org/templates/project-profile.md`) | `sync-playbook.ps1` |
| `home/CLAUDE.md` | Lines for this organization that `install.ps1` adds to the global `~/.claude/CLAUDE.md`, as a marked block that other organizations' installs leave alone | `install.ps1` |
| `tests/run-tests.ps1` | Tests for the organization's own checks. Exit 0 when they pass | `scripts/tests/run-tests.ps1` runs it last |

The base's own tests (`scripts/tests/run-tests.ps1`, `mcp` `npm test`) still pass in an organization playbook: they set
`PLAYBOOK_IGNORE_ORG=1`, which makes every script act as the base does, with the example organizations.

With an `org/org.json`:
- a project profile must name this organization; any other owner fails `profile.org`;
- the example organizations' checks never run;
- a synced project gets this organization's standards only.

## Start one

From any folder, in `pwsh`:

```powershell
pwsh ~/github/ai-playbook/scripts/new-org-playbook.ps1 -Id myorg -Name 'My Org'
```

It makes `~/github/ai-playbook-myorg` from the base, copies this starter kit into `org/`, fills in the id and name, and
commits on `main`. It pushes nothing: create the private repository on GitHub, add it as `origin`, and push when ready.
Then replace every `REPLACE` in `org/`, and run the tests (`scripts/tests/run-tests.ps1`).
