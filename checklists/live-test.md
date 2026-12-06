# Live test: Windows, macOS, Linux

Run this on each machine after `checklists/machine-setup.md`, and again after any change to `scripts/`, `tools/`,
`mcp/` or `home/`. It checks that the playbook installs and runs the same way on every OS. Each step lists what you
should see; anything else is a failure to record and remediate ("Remediate a failure" below).

Run every step in **PowerShell 7** (`pwsh`): the "PowerShell 7" app on Windows, `pwsh` in a terminal on macOS and
Linux. The commands are the same on all three; where an expected result differs by OS, the step says so.

On macOS and Linux, open Terminal and type `pwsh` first: the prompt changes to `PS /Users/<you>>` (or
`PS /home/<you>>`). Every command below is typed at that prompt, not at the `%` or `$` prompt of zsh or bash.

Set up with `scripts/bootstrap.sh`? It has already cloned the playbook and run the installer. In step 1 run only the
last line (`Set-Location ~/github/ai-playbook; git log --oneline -1`), then do every other step as written: step 2
must still show its expected result.

## Record the run

Start a transcript first. It saves every command and its output, so nothing has to be copied by hand:

```powershell
$os = if ($IsWindows) { 'windows' } elseif ($IsMacOS) { 'mac' } else { 'linux' }
Start-Transcript ~/live-test-$os.txt -Append
"OS: $([Environment]::OSVersion.VersionString)  pwsh: $($PSVersionTable.PSVersion)"
```

A transcript records only the tab (or window) it was started in. Run the whole test in that one tab. If you have to
open another (for example after installing PowerShell 7), run the same two first lines there: `-Append` adds to the
same file instead of replacing it. Before step 11, `Get-Content ~/live-test-$os.txt -Tail 5` should show your last
commands.

When a step does not match what's expected, keep going if you can and mark it in the transcript:

```powershell
"FAIL step <n>: <what you expected> / <what happened>"
```

After any command that failed, also run `"exit=$LASTEXITCODE"`, and keep any red error text in full. Then remediate it
(next section). At the end, run `Stop-Transcript` and hand `~/live-test-<os>.txt` to Claude Code.

Never paste tokens, keys or passwords into the transcript or a report. `gh auth status` masks its token; anything that
prints a secret in full is itself a failure to record (without the secret).

## Remediate a failure

Every failure goes through the same five steps, so the transcript tells the whole story:

1. **Record it** (above): `"FAIL step <n>: <expected> / <what happened>"`, the exit code and the error text.
2. **Classify it.**
   - **Machine problem**: a tool missing or not on PATH, wrong shell, not signed in, Docker not running, the clone in
     the wrong place. The playbook is fine; the machine isn't set up as `checklists/machine-setup.md` says.
   - **Playbook problem**: a script error, a wrong expected result, a missing or wrong instruction. The machine is fine;
     the playbook needs a change.
   - Not sure: treat it as a playbook problem and say so in the note.
3. **Fix it.**
   - Machine problem: use the step's row in the table below, or `checklists/machine-setup.md`.
   - Playbook problem: don't edit the clone in `~/github/ai-playbook` to get past it. Hand the transcript to Claude Code;
     the fix goes on a branch with a pull request. After it is merged, `git pull` in `~/github/ai-playbook` and run
     `~/github/ai-playbook/scripts/install.ps1` again.
4. **Record the fix**: `"FIXED step <n>: <cause> / <what you did>"`.
5. **Re-run the step from its start.** A step passes only when it gives the expected result as written. If the fix
   changed the shell or the playbook, re-run every step from the first one it could affect (a new shell: from step 0).

If a fix is not in the table below, add a row through a pull request, so the next machine gets it.

### Known failures and fixes

| Step | What you see | Kind | Fix |
|---|---|---|---|
| Any | `Stop-Transcript`: "The host is not currently transcribing", or the transcript file stops early | Process | The test moved to a tab where no transcript was started. Run the two first lines of "Record the run" in the tab you are in (`-Append` keeps the earlier part), and keep any output from the unrecorded tab (pasted into Claude Code or saved by hand) |
| Any | `Get-Process: A positional parameter cannot be found ...`, or `The term 'step' is not recognized` | Process | The pasted line included the prompt (`PS C:\...>`; `PS` runs `Get-Process`), or a note was typed without quotes. Paste only the command, and put notes in double quotes: `"FAIL step 3: ..."`. Nothing was run that changes anything |
| Any | The transcript holds lines the screen did not show: `fatal: not a git repository` and `Not a valid object name fixture^{commit}` in step 5, error messages twice, `CommandInvocation(Get-Command)` lines after a typo | Not a failure | PowerShell 7.7's transcript records error output that the scripts discard (`2>$null`) and its own command suggestions. Judge a step by its expected result (step 5: `76 passed, 0 failed`), not by these lines. Seen on macOS, 2026-11-30 |
| 0 | `$PSVersionTable.PSVersion` shows `5.1` | Machine | You are in Windows PowerShell. `winget install --id Microsoft.PowerShell -e`, then make PowerShell 7 the Windows Terminal default (`checklists/machine-setup.md`, Windows notes), open a new tab, check it shows 7.x, and start the transcript again |
| 0 | "PowerShell" is not in Terminal's Default profile list | Machine | Close every Terminal window and reopen Terminal. Still missing: Settings, + Add a new profile, New empty profile, Name `PowerShell 7`, Command line `pwsh.exe`, Save, then pick it as the default |
| 0 | Settings shortcut makes the text bigger | Machine | That was Ctrl and plus. Settings is Ctrl and the comma key, or the down arrow (˅) to the right of the tabs |
| 0 | `pwsh` not found right after installing | Machine | Open a new terminal so PATH updates. macOS: `brew install powershell`. Linux: `checklists/machine-setup.md` |
| 0 | `gh auth status`: not logged in | Machine | `gh auth login` |
| 0 | `docker info` cannot connect | Machine | Start Docker Desktop (Windows, macOS) and wait until it says running. Linux: `sudo systemctl start docker` |
| 0 | `docker info`: permission denied (Linux) | Machine | `sudo usermod -aG docker $env:USER`, log out and back in |
| 0 | `node` or `claude` not found, or Node older than 20 | Machine | Install it from `checklists/machine-setup.md`, open a new terminal |
| 1 | `gh repo clone` fails with a permission or 404 error | Machine | `gh auth login` again with the `repo` scope; check the account can see `<owner>/<repo>` |
| 1 | The folder already exists | Machine | If it is a clone of the playbook: `Set-Location ~/github/ai-playbook; git pull`. If not, move it away and clone again |
| 1 | The commit is older than GitHub's `main` | Machine | `git pull` in `~/github/ai-playbook` |
| 2 | `Run this with PowerShell 7` | Machine | Wrong shell: see the first row |
| 2 | `The playbook should be at ...` | Machine | The clone is not at `~/github/ai-playbook` (on Linux the case matters). Clone it there (step 1); use the new clone from now on |
| 2 | `running scripts is disabled on this system` (Windows) | Machine | `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`, then run the step again |
| 2 | `MISSING` for a tool this machine needs | Machine | Install it from `checklists/machine-setup.md`, open a new terminal, run the step again |
| 2 | `npm ci failed` | Machine, then playbook | Check `node -v` is 20 or later and the network works, then run it again. Still failing: playbook problem |
| 2 | `claude mcp add failed` | Playbook | Record the full output |
| 3 | A new `.bak` file on every run | Playbook | Record it: the installer should find the files the same |
| 4 | Another server (for example `MCP_DOCKER`, the Docker MCP Toolkit) is not connected | Not the playbook | Only the `ai-playbook` line counts. Note the other server in the transcript and fix it separately if you use it |
| 4 | `ai-playbook` missing or not `Connected` | Machine, then playbook | Run `node (Resolve-Path ~/github/ai-playbook/mcp/server.js).Path` and record what it prints (Ctrl+C to stop). If it says a package is missing: `Set-Location ~/github/ai-playbook/mcp; npm ci`. Then `claude mcp remove --scope user ai-playbook` and repeat step 2 |
| 5, 6 | Any test fails | Playbook | Record the test names and their output |
| 6 | Tests skipped with `PowerShell is not available` | Machine | `pwsh` is not on PATH (step 0) |
| 7 | `.ai` contains `mcp`, `scripts` or `home`; `test-cmd` starts with `powershell`; a `.DS_Store` count above 0 | Playbook | Record the listing |
| 8 | Red PowerShell errors (the FAIL result itself is expected) | Playbook | Record the errors |
| 9 | `pwsh` not recognized | Machine | Step 0 |
| 9 | `two` missing, or the exit code is not 3 | Playbook | Record the output |
| 10 | Claude Code names another playbook path | Machine | Re-run step 2 and check `~/.claude/CLAUDE.md` is the playbook's `home/CLAUDE.md`. A project's own `CLAUDE.md` can override it; test in `playbook-smoke` |
| 10 | `claude`: "Input must be provided either through stdin or as a prompt argument when using --print" | Process | A transcript is running and captures `claude`'s output, so it does not open interactively. `Stop-Transcript`, run `claude`, then `Start-Transcript ... -Append` afterwards (step 10 as written). Found on macOS, 2026-11-30 |
| 10 | The MCP tool is not available | Machine | Step 4 |
| 10 | `/new-project` not listed | Machine | Re-run step 2; check `~/.claude/commands/new-project.md` exists; restart `claude` |

## Steps

### 0. The tools are installed

Windows first: make PowerShell 7 the default in Windows Terminal, so every new tab, including the ones later steps
open, is PowerShell 7. Click the down arrow (˅) to the right of the tabs, Settings, Startup, Default profile,
**PowerShell** (not "Windows PowerShell"), Save. Open a new tab, start the transcript there, then run:

```powershell
$PSVersionTable.PSVersion
gh auth status; docker info --format '{{.ServerVersion}}'; node -v; claude --version
```

Expected: PowerShell 7.x; `gh` logged in; Docker, Node and Claude Code each print a version. If one is missing, install
it with `checklists/machine-setup.md`.
- Windows: a new Terminal tab opens PowerShell 7 without choosing it from the menu.
- macOS: PowerShell is `brew install powershell`.
- Linux: if `docker info` says permission denied, run `sudo usermod -aG docker $env:USER`, log out and back in.

### 1. Clone the playbook

```powershell
New-Item -ItemType Directory -Force ~/github | Out-Null
Set-Location ~/github
gh repo clone <owner>/<repo> ai-playbook
Set-Location ~/github/ai-playbook; git log --oneline -1
```

Expected: the latest commit on `main`, the same one GitHub shows.
- Linux: the folder is lowercase `~/github`. `Get-ChildItem ~ -Name` must not also show a `GitHub` folder holding
  another clone.

### 2. Install

```powershell
~/github/ai-playbook/scripts/install.ps1 -RegisterMcp; "exit=$LASTEXITCODE"
```

Expected:
- `Playbook:` is `C:\Users\<you>\github\ai-playbook` (Windows), `/Users/<you>/github/ai-playbook` (macOS) or
  `/home/<you>/github/ai-playbook` (Linux).
- `installed` for `CLAUDE.md` and `commands/new-project.md` on a fresh machine; `updated ... (old copy: ...bak-...)`
  where those files already existed.
- `found` for git, gh, docker, node and claude. `MISSING` is fine for a tool that machine doesn't use (for example
  `lms` and `aider` on a headless Linux host).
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

Expected: the last line is `76 passed, 0 failed`. A few `retrofit-plan: ...` lines on the way are normal; those tests
check that bad input is refused.

### 6. MCP server tests

```powershell
Set-Location ~/github/ai-playbook/mcp; npm test
```

Expected: `fail 0`. One test is skipped unless `orga-desktop-template` is cloned into `~/github`.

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
- The root holds `.ai`, `.aider.conf.yml`, `.git`, `AGENTS.md`, `CLAUDE.md`, `GEMINI.md`.
- `.ai` holds `agents`, `checklists`, `core`, `decisions`, `skills`, `stacks`, `standards`, `tasks`, `templates`,
  `tools`, `.gitattributes`, `AGENTS.md` and `PLAYBOOK_VERSION`, and **no** `mcp`, `scripts` or `home`.
- The `test-cmd:` line starts with `pwsh`.
- The `.DS_Store` count is `0` (this matters on macOS).

### 8. check-standard runs end to end

```powershell
~/github/ai-playbook/scripts/check-standard.ps1 -Target ~/github/playbook-smoke; "exit=$LASTEXITCODE"
```

Expected: starts with `check-standard: .../playbook-smoke`, ends with `Result: FAIL (...)` and `exit=1`. FAIL is right:
the empty project has no profile. The point is that it runs without red PowerShell errors.

### 9. The test wrapper

From `~/github/playbook-smoke`. Keep the single quotes on the second command:

```powershell
pwsh -NoProfile -File .ai/tools/test-with-escalation.ps1 echo hello; "exit=$LASTEXITCODE"
pwsh -NoProfile -File .ai/tools/test-with-escalation.ps1 'echo one 1>&2 && echo two 1>&2 && exit 3'; "exit=$LASTEXITCODE"
```

Expected: `hello` and `exit=0`; then `one`, `two` and `exit=3`. Both `one` and `two` must appear: the wrapper keeps the
error output of the whole line. Windows runs the line with `cmd`, macOS and Linux with `sh`.

### 10. Claude Code uses the new setup

Stop the transcript first: while it runs, PowerShell captures the output of programs it starts, so `claude` sees no
terminal and refuses to open ("Input must be provided ... when using --print"). Note the answers by hand.

```powershell
Stop-Transcript
Set-Location ~/github/playbook-smoke; claude
```

In Claude Code, ask:
- "What path do your global instructions give for the playbook?" Expected: `~/github/ai-playbook`.
- "Use the ai-playbook MCP tool to run check-standard on ~/github/playbook-smoke." Expected: a summary whose
  PASS/WARN/FAIL counts match step 8.

Type `/` and check that `/new-project` is listed. Then `/exit` (inside Claude Code; at the `PS` prompt it is an
error). Back at the `PS` prompt, restart the transcript and record what Claude Code said:

```powershell
Start-Transcript ~/live-test-$os.txt -Append
"Step 10: path <answer>; check-standard counts <match or not>; /new-project <listed or not>"
```

### 11. Clean up

```powershell
Set-Location ~; Remove-Item -Recurse -Force ~/github/playbook-smoke
Stop-Transcript
```

Old clones in other places (for example `C:\ai-playbook` or `C:\GitHub\ai-playbook` on Windows) can be deleted once
every step has passed. Don't delete a clone that a running Claude Code session is using.

## What each OS tests that the others don't

| OS | Watch | Why |
|---|---|---|
| Windows | Steps 2, 4, 9, 10 | PowerShell 7 is found by its install path; the wrapper runs through `cmd` |
| macOS | Steps 6, 7, 9, 10 | Homebrew's `pwsh` path, `.DS_Store` skipped, the wrapper runs through `sh` |
| Linux | Steps 1, 2, 5, 7 | Case-sensitive file names (`~/github` exactly), Docker without sudo, `pwsh` from a package or snap |

## Results so far

Add a line per run: date, OS, playbook commit, result (passed, passed after remediation, or failed), and the
remediations: the step and the fix for each, plus a pull request link for each playbook fix.

| Date | OS | Commit | Result | Remediations |
|---|---|---|---|---|
| 2026-11-28 | Windows 11 (10.0.26200), PowerShell 7.7.0 (winget app package) | `0b1e645` | Passed after remediation | Step 0: started in Windows PowerShell 5.1; installed PowerShell 7 and made it the Terminal default (docs: PR #23). The transcript covered only step 0 because the test moved to a new tab; the full output of steps 0-10 is in the Claude Code session (transcript `-Append` and the one-tab rule added after this run). Step 4: `MCP_DOCKER` not connected, not part of the playbook. Not run: the template-repo test in step 6 (template not in `~/github`) |
| 2026-11-30 | macOS (Darwin 27.3.0), Apple silicon, PowerShell 7.7.0 (Homebrew), Node 26.13.1 | `f6f010c` | Passed after remediation | Set up with `scripts/bootstrap.sh` (PR for branch `bootstrap-script`). Setup: Xcode license not accepted, so every `brew` install failed (`sudo xcodebuild -license accept`; the script now checks it first); an existing HTTPS clone made `git pull` prompt for a password (origin switched to SSH; the script no longer prompts); `pwsh` not found in a new Terminal because Homebrew was not on PATH in `~/.zprofile` (added `brew shellenv`; the script's step 6 now does this). Steps 0-9 passed: 76/76 script tests, MCP tests 29 pass with none skipped, 0 `.DS_Store`, wrapper `one`/`two`/`exit=3` through `sh`. Step 10: `claude` refused to open while the transcript ran (`--print` error); passed with the transcript stopped (step 10 now says to stop it): path `~/github/ai-playbook`, MCP counts match step 8, `/new-project` listed. The transcript also holds git error lines from step 5 that the screen did not show (known-failures row: not a failure) |
