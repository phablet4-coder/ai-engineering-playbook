# Playbook MCP server

This is a small, read-only [MCP](https://modelcontextprotocol.io) server for the Org A and Org B standards. Any MCP
client (Claude Code, Antigravity or Gemini CLI, LM Studio, others) can use it to do these tasks:
- ask "what's the rule for X"
- get the decision-tree answers for a project
- get the project profile template
- run `check-standard` on a project folder
- get a retrofit plan for an existing project

The server has these properties:
- **The standard files stay the source of truth.** The server reads `standards/*.md`, `standards/versions.json` and
  `templates/project-profile.md`. It runs `scripts/check-standard.ps1` and `scripts/retrofit-plan.ps1 -Stdout`. It
  never writes a file, and it has no copy of the rules. If you change the standard, the server uses the new text on the
  next call.
- **No network.** The server uses no outside services and no telemetry. The search uses a simple keyword score.
- **Runs from the playbook clone.** The server finds the playbook as the folder above `mcp/`. Thus it works from
  `~/github/ai-playbook/mcp/` and from any clone. `sync-playbook.ps1` does not copy `mcp/` into projects.
- stdio transport, Node.js 20 or later (26 is the pinned dev version). Dependencies: `@modelcontextprotocol/sdk` 1.32.2
  and `zod` 4.6.7, pinned exactly, with a lockfile.

## Tools

All tools are read-only (`readOnlyHint`). Errors come back as plain sentences, never as stack traces.

| Tool | Input | Returns |
|---|---|---|
| `list_standards` | none | Each `standards/*.md` file with a one-line summary, and the playbook version |
| `read_standard` | `name` (for example `org-b`), optional `section` (a heading) | The full file, or one section and its subsections, with the file and anchor to cite. The tool compares names with the folder listing. Thus it refuses `../../secret` |
| `find_rule` | `query`, optional `org` (`orga` / `orgb`), `shape` (`desktop` / `web` / `web-and-desktop`), `limit` | The sections that match best, each with file, heading and a `standards/<file>#<anchor>` citation. The tool does not return sections that belong only to the other organization, or to a shape that does not apply |
| `get_decision_path` | `org`, optional `shape`, `protected` (true/false), `users` (`staff`, `students`, `families`) | The answers to the five questions in `standards/README.md` (read from its tables). If the shape needs an exception. The notes that follow (student safety, restricted users). The files that apply. `chatToolFiles`: the files to give a chat-only tool |
| `get_profile_template` | optional `org`, `shape`, `protected`, `users` | `templates/project-profile.md` as written, or with the organization and shape defaults already filled in (from the org file and `versions.json`). Rows that the standard cannot answer keep `REPLACE` |
| `get_versions` | none | `standards/versions.json` |
| `run_check_standard` | `target` (full path of a project folder), optional `template`, optional `reference` (folders, relative to the project, to treat as reference material: code checks skip them, secret scans still include them) | Runs PowerShell 7 (refer to the text below) with `-NoProfile -NonInteractive -ExecutionPolicy Bypass -File scripts/check-standard.ps1 -Target <folder> -Json [-Template]`. Returns a summary and the full JSON report. The summary has the result, the PASS/WARN/FAIL/SKIP/ACCEPTED counts and the FAIL lines. Then it has the ACCEPTED lines, each with its exception file, kind and review date |
| `get_retrofit_plan` | `target` (full path of a project folder), optional `template`, optional `reference` | Runs `scripts/retrofit-plan.ps1 -Target <folder> -Stdout [-Template]` the same way. Returns the retrofit plan as Markdown (`checklists/retrofit.md`, step 3). The plan has one row for each FAIL, WARN and ACCEPTED line, with priority, rule, recommended action and an empty Decision column. `-Stdout` writes no file. If you want the plan in the project, save it as `.ai/decisions/retrofit-plan.md` yourself |

Resources: each standard file is also available as `playbook://standards/<name>` (for example
`playbook://standards/identity.md`).

`run_check_standard` obeys these rules:
- It makes sure that the target is a full path to an existing folder on this machine. A leading `~` is the home
  folder. On Windows, the path needs a drive letter. The tool refuses network `\\server\share` paths and full drives.
- It gives the path as one argument (no shell string).
- It runs PowerShell 7 by its full path, if PowerShell 7 was installed by a usual method. The usual methods are:
  Windows: MSI or winget, Microsoft Store, Scoop; macOS: Homebrew or the .pkg; Linux: packages or snap.
- If it does not find PowerShell 7 there, it runs Windows PowerShell by its full `System32` path on Windows. On other
  OSs, it runs `pwsh` from PATH.
- It runs one check at a time.
- After 180 seconds, it stops the run and all the processes that the run started (its full process tree on every OS).
  `PLAYBOOK_CHECK_TIMEOUT_MS` changes that limit, to a maximum of 600 seconds.

`get_retrofit_plan` obeys the same rules. It uses the same one-at-a-time lock and the same time limit. When the server
runs the two scripts, they are read-only. On a machine without PowerShell, the tool tells you this. Then run the script
manually.

### Settings (environment variables, all optional)

| Variable | Default | Use |
|---|---|---|
| `PLAYBOOK_ROOT` | The folder above `mcp/` | Points the server at a different playbook clone (a leading `~` is the home folder) |
| `PLAYBOOK_VERSION` | `git describe --tags --always --dirty`, else a `PLAYBOOK_VERSION` file, else `unknown` | Overrides the version that `list_standards` shows |
| `PLAYBOOK_CHECK_TIMEOUT_MS` | `180000` | The time limit for `run_check_standard` and `get_retrofit_plan` |
| `PLAYBOOK_POWERSHELL` | The first PowerShell 7 found at a known install path (`lib/playbook.js`, `powershellCandidates`); else Windows PowerShell on Windows, `pwsh` from PATH on other OSs | A different PowerShell to run `check-standard.ps1` and `retrofit-plan.ps1` with |

## Install

The quick method also registers the server with Claude Code: `~/github/ai-playbook/scripts/install.ps1 -RegisterMcp`
(`checklists/machine-setup.md`). To install it manually, run these commands in `pwsh` on any OS:

```powershell
cd ~/github/ai-playbook/mcp
npm ci
npm test
```

`npm ci` installs exactly the packages that `package-lock.json` lists into `mcp/node_modules` (Git ignores this
folder). `npm test` starts the server over stdio with the SDK client and calls each tool. The `check-standard` test
runs against `~/github/orga-desktop-template` in template mode and expects 0 FAIL. If PowerShell or that folder is
missing, the test does not run (`PLAYBOOK_TEST_TEMPLATE_REPO` points it to a different folder). The ACCEPTED and
retrofit-plan tests copy the fixture in `scripts/tests/fixtures/` to the temp folder. If PowerShell is missing,
these tests do not run. In all other cases they run.

After a `git pull` that changes `mcp/package-lock.json`, run `npm ci` again from the same folder.

## Register it in a client

Only `install.ps1 -RegisterMcp` registers the server for you, and only with Claude Code. For other clients, run or
paste the snippet yourself. Then start the client again. MCP clients start the server without a shell. Thus they need
the **full path** of `server.js`, with no `~`:

| OS | Full path of the server |
|---|---|
| Windows | `C:/Users/<you>/github/ai-playbook/mcp/server.js` |
| macOS | `/Users/<you>/github/ai-playbook/mcp/server.js` |
| Linux | `/home/<you>/github/ai-playbook/mcp/server.js` |

In `pwsh`, `(Resolve-Path ~/github/ai-playbook/mcp/server.js).Path` shows it.

### Claude Code

This command works from any folder, in `pwsh`. The user scope makes the server available in every project:

```powershell
claude mcp add --scope user ai-playbook -- node (Resolve-Path ~/github/ai-playbook/mcp/server.js).Path
```

To check it, run `claude mcp list` from any folder. It must show `ai-playbook ... Connected`. In Claude Code, `/mcp`
shows its tools. To remove it, run `claude mcp remove --scope user ai-playbook`.

### Antigravity (`agy`) and Gemini CLI

Both tools read an `mcpServers` block.
- Gemini CLI: add this block to `~/.gemini/settings.json`. If there is an existing `mcpServers` object, merge the block
  into it.
- Antigravity: open the MCP server settings of the agent panel ("Manage MCP Servers", then "View raw config"). This
  edits its `mcp_config.json`. Add the same entry.

Put your full path (table above) in `args`.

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

In LM Studio, select Program tab (right side), Install, Edit `mcp.json` (stored at `~/.lmstudio/mcp.json`). Add the
same `mcpServers` entry as above. Then local models with tool use can call `find_rule` and `get_decision_path`. They do
not have to get full files.

### Other MCP clients

A client that starts stdio servers needs only these items: command `node`, argument the full path of `server.js`
(table above), and no environment variables. To try the server manually with the MCP Inspector, run this command in
`pwsh` from any folder. The command downloads the inspector from npm:

```powershell
npx @modelcontextprotocol/inspector node (Resolve-Path ~/github/ai-playbook/mcp/server.js).Path
```

The Docker MCP Toolkit (`decisions/tool-roles.md`) is not a good location for this server. `run_check_standard` needs
PowerShell and the project folders on the host. Register the server directly with each client.

## Using it from a chat-only tool

A tool that cannot use MCP (a web chat, or a local model without tool use) can also follow the standard. Call
`get_decision_path` from a tool that can use MCP (or read `standards/README.md`). Then paste in the files that
`chatToolFiles` lists.

## Changing the server

- Put rules in `standards/*.md`, never in `lib/playbook.js`. The only fixed knowledge in the code is the shape of the
  standard:
  - the file names (`org-*.md`, `shape-*.md`)
  - the five decision-tree tables in `standards/README.md`
  - the exception rule (Org A web-only, Org B with a desktop app) that `check-standard.ps1` also uses

  If a table changes shape, `get_decision_path` tells you clearly and points to `standards/README.md`. Then update the
  parser and the tests.
- Keep the server read-only and offline. Add a test for each new tool in `test/server.test.js`. Then run `npm test`
  from the `mcp` folder.
