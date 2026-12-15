# Live test: Windows, macOS, Linux

Do this test on each machine after `checklists/machine-setup.md`. Do it again after each change to `scripts/`,
`tools/`, `mcp/` or `home/`. The test makes sure that the playbook installs and runs the same way on every OS. Each
step gives the result that you must see. If you see a different result, it is a failure. Record it and remediate it
("Remediate a failure" below).

Do every step in **PowerShell 7** (`pwsh`). On Windows, use the "PowerShell 7" app. On macOS and Linux, use `pwsh` in
a terminal. The commands are the same on all three. If an expected result is different on one OS, the step tells you.

On macOS and Linux, open Terminal and type `pwsh` first. The prompt changes to `PS /Users/<you>>` (or
`PS /home/<you>>`). Type every command below at that prompt, not at the `%` or `$` prompt of zsh or bash.

If you prepared the machine with `scripts/bootstrap.sh`, that script already cloned the playbook and ran the installer.
In step 1, run only the last line (`Set-Location ~/github/ai-playbook; git log --oneline -1`; for an organization
playbook, use `~/github/ai-playbook-<id>`). Do every other step as
written. Step 2 must still show its expected result.

## Record the run

Start a transcript first. The transcript keeps every command and its output, so you do not have to copy them by hand:

```powershell
$os = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'mac' } else { 'linux' }
Start-Transcript ~/live-test-$os.txt -Append
"OS: $([Environment]::OSVersion.VersionString)  pwsh: $($PSVersionTable.PSVersion)"
```

A transcript records only the tab (or window) where you started it. Do the full test in that one tab. If you must open
another tab (for example, after you install PowerShell 7), run the same first two lines there. `-Append` adds to the
same file and does not replace it. Before step 11, `Get-Content ~/live-test-$os.txt -Tail 5` must show your last
commands.

If a step does not give the expected result, continue if you can. Mark the failure in the transcript:

```powershell
"FAIL step <n>: <what you expected> / <what happened>"
```

If a command failed, also run `"exit=$LASTEXITCODE"` after it. Keep all red error text in full. Then remediate the
failure (next section). At the end, run `Stop-Transcript`. Then give `~/live-test-<os>.txt` to Claude Code.

Never paste tokens, keys or passwords into the transcript or a report. `gh auth status` masks its token. If a command
shows a secret in full, that is also a failure. Record that failure, but do not record the secret.

## Remediate a failure

Do the same five steps for each failure. Then the transcript gives the full history:

1. **Record it** (above): `"FAIL step <n>: <expected> / <what happened>"`, the exit code and the error text.
2. **Classify it.**
   - **Machine problem**: a tool is missing or is not on PATH, the shell is wrong, you are not signed in, Docker does
     not run, or the clone is in the wrong place. The playbook is correct. The machine setup is not as
     `checklists/machine-setup.md` says.
   - **Playbook problem**: a script error, a wrong expected result, or an instruction that is missing or wrong. The
     machine is correct. The playbook needs a change.
   - If you are not sure, treat it as a playbook problem. Write in the note that you are not sure.
3. **Fix it.**
   - For a machine problem, use the step's row in the table below, or `checklists/machine-setup.md`.
   - For a playbook problem, do not edit the clone in `~/github/ai-playbook` to bypass the failure. Give the transcript
     to Claude Code. The fix goes on a branch, with a pull request. After the merge, run `git pull` in
     `~/github/ai-playbook`. Then run `~/github/ai-playbook/scripts/install.ps1` again.
4. **Record the fix**: `"FIXED step <n>: <cause> / <what you did>"`.
5. **Re-run the step from its start.** A step passes only when it gives the expected result as written. If the fix
   changed the shell or the playbook, do all steps again from the first step that the fix could affect. For a new
   shell, start at step 0.

If a fix is not in the table below, add a row with a pull request. Then the next machine gets the fix.

### Known failures and fixes

| Step | What you see | Kind | Fix |
|---|---|---|---|
| Any | `Stop-Transcript`: "The host is not currently transcribing", or the transcript file stops early | Process | The test moved to a tab with no transcript. In the tab that you use now, run the first two lines of "Record the run" (`-Append` keeps the earlier part). Keep all output from the tab with no transcript: paste it into Claude Code or save it by hand |
| Any | `Get-Process: A positional parameter cannot be found ...`, or `The term 'step' is not recognized` | Process | The pasted line included the prompt (`PS C:\...>`; `PS` runs `Get-Process`), or you typed a note without quotes. Paste only the command. Put notes in double quotes: `"FAIL step 3: ..."`. No command ran that changes anything |
| Any | The transcript contains lines that the screen did not show: `fatal: not a git repository` and `Not a valid object name fixture^{commit}` in step 5, error messages two times, `CommandInvocation(Get-Command)` lines after a typo | Not a failure | The PowerShell 7.7 transcript records error output that the scripts discard (`2>$null`). It also records its own command suggestions. Use the expected result to judge a step (step 5: `76 passed, 0 failed`), not these lines. Seen on macOS, 2026-11-30 |
| 0 | `$PSVersionTable.PSVersion` shows `5.1` | Machine | You are in Windows PowerShell. Run `winget install --id Microsoft.PowerShell -e`. Make PowerShell 7 the Windows Terminal default (`checklists/machine-setup.md`, Windows notes). Open a new tab. Make sure that it shows 7.x. Start the transcript again |
| 0 | "PowerShell" is not in Terminal's Default profile list | Machine | Close all Terminal windows. Open Terminal again. If it is still missing, select Settings, + Add a new profile, New empty profile. Set Name to `PowerShell 7` and Command line to `pwsh.exe`. Select Save. Then select it as the default |
| 0 | Settings shortcut makes the text bigger | Machine | That key combination was Ctrl and plus. For Settings, use Ctrl and the comma key, or the down arrow (˅) to the right of the tabs |
| 0 | `pwsh` not found right after installing | Machine | Open a new terminal, so that PATH updates. macOS: `brew install powershell`. Linux: `checklists/machine-setup.md` |
| 0 | `gh auth status`: not logged in | Machine | `gh auth login` |
| 0 | `docker info` cannot connect | Machine | Start Docker Desktop (Windows, macOS). Wait until it says running. Linux: `sudo systemctl start docker` |
| 0 | `docker info`: permission denied (Linux) | Machine | Run `sudo usermod -aG docker $env:USER`. Then sign out and sign in again |
| 0 | `node` or `claude` not found, or Node older than 20 | Machine | Install it from `checklists/machine-setup.md`. Then open a new terminal |
| 1 | `gh repo clone` fails with a permission or 404 error | Machine | Run `gh auth login` again with the `repo` scope. Make sure that the account can see `<owner>/<repo>` |
| 1 | The folder already exists | Machine | If it is a clone of the playbook, run `Set-Location ~/github/ai-playbook; git pull`. If not, move it to a different folder and clone again |
| 1 | The commit is older than GitHub's `main` | Machine | Run `git pull` in `~/github/ai-playbook` |
| 2 | `Run this with PowerShell 7` | Machine | Wrong shell: see the row where `$PSVersionTable.PSVersion` shows `5.1` |
| 2 | `The playbook should be at ...` | Machine | The clone is not at `~/github/ai-playbook` (on Linux, letter case is important). Clone it there (step 1). Use the new clone from now on |
| 2 | `running scripts is disabled on this system` (Windows) | Machine | Run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`. Then do the step again |
| 2 | `MISSING` for a tool this machine needs | Machine | Install it from `checklists/machine-setup.md`. Open a new terminal. Do the step again |
| 2 | `npm ci failed` | Machine, then playbook | Make sure that `node -v` is 20 or later and that the network works. Then run it again. If it still fails, it is a playbook problem |
| 2 | `claude mcp add failed` | Playbook | Record the full output |
| 3 | A new `.bak` file on every run | Playbook | Record it. The installer must find that the files are the same |
| 4 | Another server (for example `MCP_DOCKER`, the Docker MCP Toolkit) is not connected | Not the playbook | Only the `ai-playbook` line is important. Write a note about the other server in the transcript. If you use that server, fix it separately |
| 4 | `ai-playbook` missing or not `Connected` | Machine, then playbook | Run `node (Resolve-Path ~/github/ai-playbook/mcp/server.js).Path`. Record what it prints (use Ctrl+C to stop it). If it says that a package is missing, run `Set-Location ~/github/ai-playbook/mcp; npm ci`. Then run `claude mcp remove --scope user ai-playbook`. Do step 2 again |
| 5, 6 | Any test fails | Playbook | Record the test names and their output |
| 6 | Tests skipped with `PowerShell is not available` | Machine | `pwsh` is not on PATH (step 0) |
| 7 | `.ai` contains `mcp`, `scripts` or `home`; `test-cmd` starts with `powershell`; a `.DS_Store` count above 0 | Playbook | Record the list of files |
| 8 | Red PowerShell errors (the FAIL result itself is expected) | Playbook | Record the errors |
| 9 | `pwsh` not recognized | Machine | Step 0 |
| 9 | `two` missing, or the exit code is not 3 | Playbook | Record the output |
| 10 | Claude Code names another playbook path | Machine | Do step 2 again. Make sure that `~/.claude/CLAUDE.md` is the playbook's `home/CLAUDE.md`. A project's own `CLAUDE.md` can override it, so do the test in `playbook-smoke` |
| 10 | `claude`: "Input must be provided either through stdin or as a prompt argument when using --print" | Process | A transcript runs and captures the output of `claude`, so `claude` does not open in interactive mode. Run `Stop-Transcript`. Run `claude`. Then run `Start-Transcript ... -Append` (step 10 as written). Found on macOS, 2026-11-30 |
| 10 | The MCP tool is not available | Machine | Step 4 |
| 10 | `/new-project` not listed | Machine | Do step 2 again. Make sure that `~/.claude/commands/new-project.md` exists. Start `claude` again |

## Steps

### 0. The tools are installed

On Windows, first make PowerShell 7 the default in Windows Terminal. Then every new tab is PowerShell 7, also the tabs
that later steps open. Select the down arrow (˅) to the right of the tabs, then Settings, Startup, Default profile,
**PowerShell** (not "Windows PowerShell") and Save. Open a new tab. Start the transcript there. Then run:

```powershell
$PSVersionTable.PSVersion
gh auth status; docker info --format '{{.ServerVersion}}'; node -v; claude --version
```

Expected: PowerShell 7.x; `gh` logged in; Docker, Node and Claude Code each print a version. If one is missing,
install it with `checklists/machine-setup.md`.
- Windows: a new Terminal tab opens PowerShell 7. You do not have to select it from the menu.
- macOS: to install PowerShell, run `brew install powershell`.
- Linux: if `docker info` says permission denied, run `sudo usermod -aG docker $env:USER`. Then sign out and sign in
  again.

### 1. Clone the playbook

```powershell
New-Item -ItemType Directory -Force ~/github | Out-Null
Set-Location ~/github
gh repo clone <owner>/<repo> ai-playbook
Set-Location ~/github/ai-playbook; git log --oneline -1
```

Expected: the latest commit on `main`. It is the same commit that GitHub shows.
- Linux: the folder is lowercase `~/github`. `Get-ChildItem ~ -Name` must not also show a `GitHub` folder that
  contains another clone.

### 2. Install

```powershell
~/github/ai-playbook/scripts/install.ps1 -RegisterMcp; "exit=$LASTEXITCODE"
```

Expected:
- `Playbook:` is `C:\Users\<you>\github\ai-playbook` (Windows), `/Users/<you>/github/ai-playbook` (macOS) or
  `/home/<you>/github/ai-playbook` (Linux).
- On a new machine: `installed` for `CLAUDE.md` and `commands/new-project.md`. If those files already existed:
  `updated ... (old copy: ...bak-...)`.
- `found` for git, gh, docker, node and claude. `MISSING` is acceptable for a tool that the machine does not use (for
  example, `lms` and `aider` on a headless Linux host).
- `packages installed (npm ci)`, then `registered with Claude Code`.
- `exit=0`.

### 3. Install again

```powershell
~/github/ai-playbook/scripts/install.ps1 -RegisterMcp
```

Expected: `same` for both files, `already registered with Claude Code`, and no new `.bak` file.

### 4. The MCP server is connected

```powershell
claude mcp list
```

Expected: `ai-playbook: node .../github/ai-playbook/mcp/server.js - ✓ Connected`.

### 5. Script tests

```powershell
~/github/ai-playbook/scripts/tests/run-tests.ps1
```

Expected: the last line is `76 passed, 0 failed`. Some `retrofit-plan: ...` lines before the end are normal. Those
tests make sure that the code refuses bad input.

### 6. MCP server tests

```powershell
Set-Location ~/github/ai-playbook/mcp; npm test
```

Expected: `fail 0`. If `~/github` does not contain a clone of `orga-desktop-template`, one test is skipped.

### 7. Sync into a throwaway project

```powershell
New-Item -ItemType Directory -Force ~/github/playbook-smoke | Out-Null
Set-Location ~/github/playbook-smoke; git init -q -b main
~/github/ai-playbook/scripts/sync-playbook.ps1 -Target ~/github/playbook-smoke
Get-ChildItem -Force -Name; Get-ChildItem .ai -Name
Select-String 'test-cmd' .aider.conf.yml
Get-ChildItem .ai -Recurse -Force -Filter .DS_Store | Measure-Object | ForEach-Object Count
```

Expected:
- `Synced playbook ... to .../playbook-smoke/.ai`.
- The root contains `.ai`, `.aider.conf.yml`, `.git`, `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`.
- `.ai` contains `agents`, `checklists`, `core`, `decisions`, `skills`, `stacks`, `standards`, `tasks`, `templates`,
  `tools`, `.gitattributes`, `AGENTS.md` and `PLAYBOOK_VERSION`, and **no** `mcp`, `scripts` or `home`.
- The `test-cmd:` line starts with `pwsh`.
- The `.DS_Store` count is `0` (this is important on macOS).

### 8. check-standard runs end to end

```powershell
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/playbook-smoke; "exit=$LASTEXITCODE"
```

Expected: the output starts with `check-standard: .../playbook-smoke`. It ends with `Result: FAIL (...)` and `exit=1`.
FAIL is correct, because the empty project has no profile. This step makes sure that the script runs without red
PowerShell errors.

### 9. The test wrapper

Run these commands from `~/github/playbook-smoke`. Keep the single quotes on the second command:

```powershell
pwsh -NoProfile -File .ai/tools/test-with-escalation.ps1 echo hello; "exit=$LASTEXITCODE"
pwsh -NoProfile -File .ai/tools/test-with-escalation.ps1 'echo one 1>&2 && echo two 1>&2 && exit 3'; "exit=$LASTEXITCODE"
```

Expected: `hello` and `exit=0`; then `one`, `two` and `exit=3`. Both `one` and `two` must show, because the wrapper
keeps the error output of the full line. Windows runs the line with `cmd`. macOS and Linux run it with `sh`.

### 10. Claude Code uses the new setup

Stop the transcript first. While the transcript runs, PowerShell captures the output of the programs that it starts.
Then `claude` sees no terminal and refuses to open ("Input must be provided ... when using --print"). Record the
answers by hand.

```powershell
Stop-Transcript
Set-Location ~/github/playbook-smoke; claude
```

In Claude Code, ask:
- "What path do your global instructions give for the playbook?" Expected: `~/github/ai-playbook`.
- "Use the ai-playbook MCP tool to run check-standard on ~/github/playbook-smoke." Expected: a summary with
  PASS/WARN/FAIL counts that are the same as in step 8.

Type `/`. Make sure that the list shows `/new-project`. Then type `/exit` in Claude Code (at the `PS` prompt, it gives
an error). At the `PS` prompt, start the transcript again. Record what Claude Code said:

```powershell
Start-Transcript ~/live-test-$os.txt -Append
"Step 10: path <answer>; check-standard counts <match or not>; /new-project <listed or not>"
```

### 11. Clean up

```powershell
Set-Location ~; Remove-Item -Recurse -Force ~/github/playbook-smoke
Stop-Transcript
```

Do not delete a clone that an active Claude Code session uses. After every step passes, you can delete old clones in
other locations (for example `C:\ai-playbook` or `C:\GitHub\ai-playbook` on Windows).

## What each OS tests that the others don't

| OS | Watch | Why |
|---|---|---|
| Windows | Steps 2, 4, 9, 10 | The scripts find PowerShell 7 by its install path; the wrapper runs through `cmd` |
| macOS | Steps 6, 7, 9, 10 | Homebrew's `pwsh` path, `.DS_Store` skipped, the wrapper runs through `sh` |
| Linux | Steps 1, 2, 5, 7 | Case-sensitive file names (`~/github` exactly), Docker without sudo, `pwsh` from a package or snap |

## Results so far

Add one line for each run. Give the date, the OS, the playbook commit and the result (passed, passed after
remediation, or failed). Also give the remediations: the step and the fix for each, and a pull request link for each
playbook fix.

| Date | OS | Commit | Result | Remediations |
|---|---|---|---|---|
| 2026-11-28 | Windows 11 (10.0.26200), PowerShell 7.7.0 (winget app package) | `0b1e645` | Passed after remediation | Step 0: started in Windows PowerShell 5.1; installed PowerShell 7 and made it the Terminal default (docs: PR #23). The transcript covered only step 0 because the test moved to a new tab; the full output of steps 0-10 is in the Claude Code session (transcript `-Append` and the one-tab rule added after this run). Step 4: `MCP_DOCKER` not connected, not part of the playbook. Not run: the template-repo test in step 6 (template not in `~/github`) |
| 2026-11-30 | macOS (Darwin 27.3.0), Apple silicon, PowerShell 7.7.0 (Homebrew), Node 26.13.1 | `f6f010c` | Passed after remediation | Set up with `scripts/bootstrap.sh` (PR for branch `bootstrap-script`). Setup: Xcode license not accepted, so every `brew` install failed (`sudo xcodebuild -license accept`; the script now checks it first); an existing HTTPS clone made `git pull` prompt for a password (origin switched to SSH; the script no longer prompts); `pwsh` not found in a new Terminal because Homebrew was not on PATH in `~/.zprofile` (added `brew shellenv`; the script's step 6 now does this). Steps 0-9 passed: 76/76 script tests, MCP tests 29 pass with none skipped, 0 `.DS_Store`, wrapper `one`/`two`/`exit=3` through `sh`. Step 10: `claude` refused to open while the transcript ran (`--print` error); passed with the transcript stopped (step 10 now says to stop it): path `~/github/ai-playbook`, MCP counts match step 8, `/new-project` listed. The transcript also holds git error lines from step 5 that the screen did not show (known-failures row: not a failure) |
