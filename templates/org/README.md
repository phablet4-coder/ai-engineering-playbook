# Organization playbooks

An organization playbook is a private copy of this playbook for one organization. It holds the standards and checks
of that organization, and nothing about other organizations. You make a change that affects all organizations one time,
in the base playbook. Each organization playbook then gets that change from the base.

```
the base playbook            core rules, stacks, the security scan and probe, the checkers
   ├── ai-playbook-<org-a>   one organization
   └── ai-playbook-<org-b>   another, with no access to the first
```

## How it stays in step with the base

- `scripts/new-org-playbook.ps1` creates the organization playbook from the base. Its git history starts from the
  history of the base, and the base is its `upstream` remote.
- **It only adds files under `org/`**, plus `.github/README.md`. GitHub shows that file on the home page of the
  repository in place of the base `README.md`. Put the setup guide of the organization in that file. The organization
  playbook never edits a base file. If the organization needs a change in a base file, make the change in the base
  first. Then pull it into the organization playbook. Thus a pull from the base never has conflicts.
- To pull the changes from the base, run `pwsh <playbook folder>/scripts/update-from-base.ps1`. The script merges
  `upstream/main` into a new branch and pushes nothing. You review the branch and open the pull request.

## What goes in `org/`

| Path | What it holds | Read by |
|---|---|---|
| `org.json` | The id of the organization (lower case, used in check ids). Its name. How a project profile names it (`profileMatch`, a regular expression; default: the name). Its main standard file. Its allowed app shapes (`desktop`, `web`, `webdesktop`) and default shape. Its database (`database`: `sqlserver`, the default, with stored procedures only; or `postgresql`, with prepared statements). Notes that the decision path always adds. Profile defaults (`profileDefaults`, plus `profileDefaultsProtected` and `profileDefaultsPublic`, with the row names of the profile as keys) | `check-standard.ps1`, the MCP server |
| `standards/` | The standard: `README.md` (the decision tree; keep its table layout), the main file named in `org.json`, any other files (identity, servers, shapes, UI), and `versions.json` | `sync-playbook.ps1` puts this folder in the `.ai/standards/` of a project **in place of** the example standards. The checkers and the MCP server read it |
| `checks.ps1` | Checks that only this organization has. Their ids start with the organization id | `check-standard.ps1` |
| `retrofit.json` | How to fix each of those check ids | `retrofit-plan.ps1` |
| `check-host-org.sh` | The server OS of the organization and its own server checks | `check-host.sh` |
| `checklists/`, `templates/`, `stacks/`, `skills/` and other folders | Files that add to, or replace, the base files of the same name in the `.ai/` folder of a project (for example `org/checklists/release.md`, `org/templates/project-profile.md`) | `sync-playbook.ps1` |
| `home/CLAUDE.md` | Lines for this organization that `install.ps1` adds to the global `~/.claude/CLAUDE.md`. They are in a marked block. The installs of other organizations do not change that block | `install.ps1` |
| `tests/run-tests.ps1` | Tests for the checks of the organization. They exit 0 when they pass | `scripts/tests/run-tests.ps1` runs it last |

The tests of the base (`scripts/tests/run-tests.ps1`, `mcp` `npm test`) still pass in an organization playbook. They
set `PLAYBOOK_IGNORE_ORG=1`. This makes every script operate as the base does, with the example organizations.

With an `org/org.json`:
- a project profile must name this organization. A profile with any other owner fails `profile.org`;
- the checks of the example organizations never run;
- a synced project gets only the standards of this organization.

## Start one

Run this command from any folder, in `pwsh`:

```powershell
pwsh ~/github/ai-playbook/scripts/new-org-playbook.ps1 -Id myorg -Name 'My Org'
```

The script makes `~/github/ai-playbook-myorg` from the base. It copies this starter kit into `org/`, writes the id and
name, and commits on `main`. It pushes nothing. Then do these steps:

1. Replace every `REPLACE` in `org/`.
2. Run the tests (`scripts/tests/run-tests.ps1`).
3. Create the private repository on GitHub.
4. Add it as `origin`.
5. When you are ready, push.
