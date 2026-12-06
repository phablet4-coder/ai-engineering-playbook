# Playbook MCP server

A small, read-only [MCP](https://modelcontextprotocol.io) server for the Org A and Org B standards. Any MCP client
(Claude Code, Antigravity or Gemini CLI, LM Studio, others) can ask it "what's the rule for X", get the decision-tree
answers for a project, get the project profile template, run `check-standard` on a project folder, and get a retrofit
plan for an existing project.

- **The standard files stay the source of truth.** The server reads `standards/*.md`, `standards/versions.json`,
  `templates/project-profile.md` and runs `scripts/check-standard.ps1` and `scripts/retrofit-plan.ps1 -Stdout`. It
  never writes a file and has no copy of the
  rules: change the standard, and the server answers from the new text on the next call.
- **No network.** No outside services, no telemetry. Search is simple keyword scoring.
- **Runs from the playbook clone.** It finds the playbook as the folder above `mcp/`, so it works from
  `~/github/ai-playbook/mcp/` and from any clone. `sync-playbook.ps1` does not copy `mcp/` into projects.
- stdio transport, Node.js 20 or later (26 is the pinned dev version). Dependencies: `@modelcontextprotocol/sdk` 1.32.2
  and `zod` 4.6.7, pinned exactly, with a lockfile.

## Tools

All tools are read-only (`readOnlyHint`). Errors come back as plain sentences, never stack traces.

| Tool | Input | Returns |
|---|---|---|
| `list_standards` | none | Each `standards/*.md` file with a one-line summary, and the playbook version |
| `read_standard` | `name` (for example `org-b`), optional `section` (a heading) | The whole file, or one section and its subsections, with the file and anchor to cite. Names are checked against the folder listing, so `../../secret` is refused |
| `find_rule` | `query`, optional `org` (`orga` / `orgb`), `shape` (`desktop` / `web` / `web-and-desktop`), `limit` | The best-matching sections, each with file, heading and a `standards/<file>#<anchor>` citation. Sections that belong only to the other organization, or to a shape that doesn't apply, are left out |
| `get_decision_path` | `org`, optional `shape`, `protected` (true/false), `users` (`staff`, `students`, `families`) | The answers to the five questions in `standards/README.md` (read from its tables), whether the shape needs an exception, notes that follow (student safety, restricted users), the files that apply and `chatToolFiles`: the files to give a chat-only tool |
| `get_profile_template` | optional `org`, `shape`, `protected`, `users` | `templates/project-profile.md` as written, or pre-filled with the organization and shape defaults (from the org file and `versions.json`). Rows the standard can't answer keep `REPLACE` |
| `get_versions` | none | `standards/versions.json` |
| `run_check_standard` | `target` (full path of a project folder), optional `template`, optional `reference` (folders, relative to the project, to treat as reference material: skipped by code checks, still scanned for secrets) | Runs PowerShell 7 (see below) with `-NoProfile -NonInteractive -ExecutionPolicy Bypass -File scripts/check-standard.ps1 -Target <folder> -Json [-Template]` and returns a summary (result, PASS/WARN/FAIL/SKIP/ACCEPTED counts, the FAIL lines, then the ACCEPTED lines with the exception file, kind and review date of each) and the full JSON report |
| `get_retrofit_plan` | `target` (full path of a project folder), optional `template`, optional `reference` | Runs `scripts/retrofit-plan.ps1 -Target <folder> -Stdout [-Template]` the same way and returns the retrofit plan as Markdown (`checklists/retrofit.md`, step 3): one row per FAIL, WARN and ACCEPTED line with priority, rule, suggested action and an empty Decision column. `-Stdout` writes no file; save it as `.ai/decisions/retrofit-plan.md` yourself if you want it in the project |

Resources: each standard file is also available as `playbook://standards/<name>` (for example
`playbook://standards/identity.md`).

`run_check_standard` checks that the target is a full path to an existing folder on this machine (a leading `~` is the
home folder; on Windows it needs a drive letter, and network `\\server\share` paths and whole drives are refused), passes
it as one argument (no shell string), runs PowerShell 7 by its full path where it is installed by the usual methods
(Windows: MSI or winget, Microsoft Store, Scoop; macOS: Homebrew or the .pkg; Linux: packages or snap), else Windows
PowerShell by its full `System32` path on Windows and `pwsh` from PATH elsewhere, runs one check at a time, and stops
the run, with everything it started (its whole process tree on every OS), after 180 seconds (`PLAYBOOK_CHECK_TIMEOUT_MS` changes that, up to 600 seconds).
`get_retrofit_plan` follows the same rules and shares the one-at-a-time lock and the time limit. Both scripts are
read-only as run here. On a machine without PowerShell the tool says so; run the script by hand instead.

### Settings (environment variables, all optional)

| Variable | Default | Use |
|---|---|---|
| `PLAYBOOK_ROOT` | The folder above `mcp/` | Point the server at another playbook clone (a leading `~` is the home folder) |
| `PLAYBOOK_VERSION` | `git describe --tags --always --dirty`, else a `PLAYBOOK_VERSION` file, else `unknown` | Override the version `list_standards` reports |
| `PLAYBOOK_CHECK_TIMEOUT_MS` | `180000` | Time limit for `run_check_standard` and `get_retrofit_plan` |
| `PLAYBOOK_POWERSHELL` | The first PowerShell 7 found at a known install path (`lib/playbook.js`, `powershellCandidates`); else Windows PowerShell on Windows, `pwsh` from PATH elsewhere | Another PowerShell to run `check-standard.ps1` and `retrofit-plan.ps1` with |

## Install

The quick way, which also registers it with Claude Code: `~/github/ai-playbook/scripts/install.ps1 -RegisterMcp`
(`checklists/machine-setup.md`). By hand, in `pwsh` on any OS:

```powershell
cd ~/github/ai-playbook/mcp
npm ci
npm test
```

`npm ci` installs exactly what `package-lock.json` lists into `mcp/node_modules` (ignored by Git). `npm test` starts the
server over stdio with the SDK client and calls every tool. The `check-standard` test runs against
`~/github/orga-desktop-template` in template mode and expects 0 FAIL; it is skipped when PowerShell or that folder is
missing (`PLAYBOOK_TEST_TEMPLATE_REPO` points it elsewhere). The ACCEPTED and retrofit-plan tests copy the fixture in
`scripts/tests/fixtures/` to the temp folder and are skipped only when PowerShell is missing.

After a `git pull` that changes `mcp/package-lock.json`, run `npm ci` again from the same folder.

## Register it in a client

Only `install.ps1 -RegisterMcp` registers anything for you, and only with Claude Code. For other clients, run or paste
the snippet yourself, then restart the client. MCP clients start the server without a shell, so they need the **full
path** of `server.js`, with no `~`:

| OS | Full path of the server |
|---|---|
| Windows | `C:/Users/<you>/github/ai-playbook/mcp/server.js` |
| macOS | `/Users/<you>/github/ai-playbook/mcp/server.js` |
| Linux | `/home/<you>/github/ai-playbook/mcp/server.js` |

`(Resolve-Path ~/github/ai-playbook/mcp/server.js).Path` in `pwsh` prints it.

### Claude Code

Works from any folder, in `pwsh` (user scope makes it available in every project):

```powershell
claude mcp add --scope user ai-playbook -- node (Resolve-Path ~/github/ai-playbook/mcp/server.js).Path
```

Check it, from any folder: `claude mcp list` (it should say `ai-playbook ... Connected`). Inside Claude Code, `/mcp`
shows its tools. To remove it: `claude mcp remove --scope user ai-playbook`.

### Antigravity (`agy`) and Gemini CLI

Both read an `mcpServers` block. Gemini CLI: add this to `~/.gemini/settings.json` (merge it into the existing
`mcpServers` object if there is one). Antigravity: open the agent panel's MCP server settings ("Manage MCP Servers",
then "View raw config"), which edits its `mcp_config.json`, and add the same entry. Put your full path (table above) in
`args`.

```json
{
  "mcpServers": {
    "ai-playbook": {
      "command": "node",
      "args": ["/home/<you>/github/ai-playbook/mcp/server.js"]
    }
  }
}
```

### LM Studio

In LM Studio: Program tab (right side), Install, Edit `mcp.json` (stored at `~/.lmstudio/mcp.json`). Add the
same `mcpServers` entry as above. Local models with tool use can then call `find_rule` and `get_decision_path` instead
of being handed whole files.

### Other MCP clients

Any client that starts stdio servers needs only: command `node`, argument the full path of `server.js` (table above), no
environment variables. To try it by hand with the MCP Inspector (downloads the inspector from npm), from any folder, in
`pwsh`:

```powershell
npx @modelcontextprotocol/inspector node (Resolve-Path ~/github/ai-playbook/mcp/server.js).Path
```

The Docker MCP Toolkit (`decisions/tool-roles.md`) is not a good home for this server: `run_check_standard` needs
PowerShell and the project folders on the host. Register it with each client directly.

## Using it from a chat-only tool

A tool that can't use MCP (a web chat, or a local model without tool use) can still follow the standard: call
`get_decision_path` from a tool that can (or read `standards/README.md`), and paste in the files listed in
`chatToolFiles`.

## Changing the server

- Rules belong in `standards/*.md`, never in `lib/playbook.js`. The only fixed knowledge in the code is the shape of the
  standard: the file names (`org-*.md`, `shape-*.md`), the five decision-tree tables in `standards/README.md`, and the
  exception rule (Org A web-only, Org B with a desktop app) that `check-standard.ps1` also uses. If a table changes shape,
  `get_decision_path` says so plainly and points at `standards/README.md`; update the parser and the tests.
- Keep it read-only and offline. Add a test for every new tool in `test/server.test.js`, then run `npm test` from the
  `mcp` folder.
