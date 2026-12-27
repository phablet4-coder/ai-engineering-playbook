# Machine setup (Windows, macOS, Linux)

Do this procedure one time on each machine. At the end, all machines are the same:
- the same tools are on PATH
- the playbook is cloned at **`~/github/ai-playbook`**
- the same files are in `~/.claude/`

GitHub is the source. A machine gets the playbook with a clone and gets updates with a pull. No part of a project
depends on the OS that you used to prepare it.

`~` is your home folder: `C:\Users\<you>` on Windows, `/Users/<you>` on macOS, `/home/<you>` on Linux. Use forward
slashes in paths. PowerShell 7, Git and Docker also accept them on Windows.

Run the commands in **PowerShell 7** (`pwsh`) on every OS. Then the commands are the same on all machines. On Windows,
use the "PowerShell 7" app or `pwsh` in Windows Terminal. Do not use "Windows PowerShell" (5.1). Install `pwsh` first
(step 1).

**macOS and Linux shortcut:** `scripts/bootstrap.sh` does steps 1 to 4 in one run, in bash (a new machine possibly does
not have `pwsh` yet). The script does these tasks:
- On macOS, it checks Apple's developer tools and Homebrew. If they are missing, it starts their installs.
- It checks each tool and installs the required tools that are missing (Homebrew on macOS). `--all` also installs
  Aider and LM Studio. `--check` installs nothing and only shows what is missing. On Linux, it shows the install steps
  for the tools that it cannot install.
- It updates Node.js if it is older than version 20 (macOS).
- It starts Docker Desktop if it is not running (macOS), and it checks for 10 GB of free disk space.
- It starts `gh auth login` if the GitHub CLI is not signed in.
- It clones the playbook to `~/github/ai-playbook` and each project repo that you name. For an organization playbook,
  it uses `~/github/ai-playbook-<id>`.
- Then it runs `install.ps1 -RegisterMcp -SecurityAudit`.

You can safely run it again. It works from any folder: `bash bootstrap.sh my-project`. For an organization playbook,
add `--org <id>`, or run the copy of the script that is in a clone of that playbook. Then do step 5.

## 1. Install the tools

This table shows which machines need which tools:

| Tool | Why | Needed on |
|---|---|---|
| Git | Each project is a Git repo | Every machine |
| GitHub CLI (`gh`) | Clones the private repos. Opens pull requests | Every machine |
| PowerShell 7 (`pwsh`) | Runs the playbook scripts and the Aider test wrapper | Every machine |
| Docker | Each project runs and tests in Docker. The security scan and probe run their tools in it | Every machine |
| Node.js 20 or later | Runs the playbook MCP server (`mcp/`) | Every machine that runs Claude Code |
| Claude Code (`claude`) | Writes tasks and tests. Does reviews | Every machine you work on |
| Aider (`aider`) | Controls the local model | Machines that run the local model |
| LM Studio and `lms` | Runs the local model | Machines that run the local model (needs a desktop) |
| Antigravity (`agy`) | Refines | Machines you refine on |

This table shows how to install the tools. If a command here does not work now, use the install page of the tool.

| Tool | Windows (winget) | macOS (Homebrew) | Linux (Ubuntu or Debian) |
|---|---|---|---|
| Git | `winget install --id Git.Git -e` | `brew install git` | `sudo apt install git` |
| GitHub CLI | `winget install --id GitHub.cli -e` | `brew install gh` | The apt repository on [cli.github.com](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) |
| PowerShell 7 | `winget install --id Microsoft.PowerShell -e` | `brew install powershell` (the formula. The old cask is deprecated. If you have it, first run `brew uninstall --cask powershell`) | Microsoft's page for [Ubuntu](https://learn.microsoft.com/powershell/scripting/install/install-ubuntu) or [Debian](https://learn.microsoft.com/powershell/scripting/install/install-debian). On Ubuntu, `sudo snap install powershell --classic` also works |
| Docker | `winget install --id Docker.DockerDesktop -e` | `brew install --cask docker-desktop` | Docker Engine with the compose plugin, from [docs.docker.com/engine/install](https://docs.docker.com/engine/install/) |
| Node.js | `winget install --id OpenJS.NodeJS.LTS -e` | `brew install node` | [nodejs.org/en/download](https://nodejs.org/en/download) (nvm or the NodeSource packages) |
| Claude Code | `irm https://claude.ai/install.ps1 \| iex` | `curl -fsSL https://claude.ai/install.sh \| bash` | `curl -fsSL https://claude.ai/install.sh \| bash` |
| Aider | `irm https://aider.chat/install.ps1 \| iex` | `curl -LsSf https://aider.chat/install.sh \| sh` | `curl -LsSf https://aider.chat/install.sh \| sh` |
| LM Studio | `winget install --id ElementLabs.LMStudio -e` | `brew install --cask lm-studio` | The AppImage from [lmstudio.ai](https://lmstudio.ai) |
| Antigravity | Google's Antigravity download page | Google's Antigravity download page | Google's Antigravity download page |

After you install the tools:
- Open a new terminal. The PATH changes then apply.
- `lms` comes with LM Studio. If the terminal cannot find `lms`, start LM Studio one time. Then run
  `~/.lmstudio/bin/lms bootstrap`.
- The Aider installer puts `aider` in `~/.local/bin`. If the terminal cannot find `aider`, add that folder to PATH.
- Make sure that `agy --version` works. If it does not work, add the Antigravity `bin` folder to PATH.
- Linux: give your user permission to run Docker without sudo. Run `sudo usermod -aG docker $env:USER` (in `pwsh`; in
  bash it is `$USER`). Then sign out and sign in again.
- Windows: make PowerShell 7 the default in Windows Terminal. Click the down arrow (˅) to the right of the tabs. Then
  select Settings (or push Ctrl and the comma key), Startup, Default profile, **PowerShell** (runs `pwsh.exe`; not
  "Windows PowerShell"), Save. If it is not in the list, close all Terminal windows and open Terminal again. Terminal
  looks for new shells only when it starts. Winget installs PowerShell 7 as an app package, thus it is not in
  `C:\Program Files`. If it is still not in the list, select Settings, + Add a new profile, New empty profile. Set Name
  to `PowerShell 7` and Command line to `pwsh.exe`. Select Save. Then select it as the default profile. If you see no
  tab bar, you have the old console window, not Windows Terminal. Open "Terminal" from Start. If it is missing, install
  it with `winget install --id Microsoft.WindowsTerminal -e`.
- Windows: PowerShell 7 runs local scripts by default (its policy is RemoteSigned). If it tells you that scripts are
  disabled, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` one time.
- The host does not need Python or PHP. Projects run them in Docker.
- Security tools (`checklists/security.md`, "What you need"): you do not install anything. The scan and the probe
  download their pinned Docker images when they first run. The images are approximately 4.5 GB in total (OWASP ZAP is
  approximately 3.5 GB of it). Keep that much free disk space for Docker. On Linux, use Docker Engine 20.10 or later.

## 2. Sign in

These commands work from any folder:

```powershell
gh auth login
claude          # first run asks you to sign in; /exit afterwards
docker info     # Docker Desktop must be running on Windows and macOS
```

## 3. Clone the playbook

These commands work from any folder. Clone the playbook with `gh` into a folder with the name `ai-playbook`. The name of
the repository on GitHub is not important:

```powershell
New-Item -ItemType Directory -Force ~/github | Out-Null
Set-Location ~/github
gh repo clone <owner>/<repo> ai-playbook
```

Put the clones of your other projects in `~/github/` too. The documents use `~/github/<repo>` for them.

Clone an organization playbook (`templates/org/README.md`) next to it as `ai-playbook-<id>`. The id is in its
`org/org.json`. For example: `gh repo clone <owner>/<org-repo> ai-playbook-acme`. Also run its `scripts/install.ps1`.
This script adds the lines of the organization to the global `CLAUDE.md`. It also registers its own MCP server
(`ai-playbook-acme`), next to the other servers.

## 4. Install the Claude Code files

This command works from any folder:

```powershell
~/github/ai-playbook/scripts/install.ps1 -RegisterMcp -SecurityAudit
```

The script does these tasks:
- It makes sure that the clone is at `~/github/ai-playbook`.
- It copies `home/` into `~/.claude/` (the global `CLAUDE.md` and the `/new-project` command). Before it changes a
  file, it makes a backup of that file.
- It shows the tools that it finds and the tools that are missing.
- With `-RegisterMcp`, it installs the packages of the MCP server and registers the server with Claude Code.
- With `-SecurityAudit`, it installs the Cloudflare security-audit skill at a reviewed commit
  (`checklists/security.md`).

Install each tool that it shows as missing. Run the script again. Do these two steps again until the list is complete.
For other MCP clients (Antigravity, LM Studio), refer to `mcp/README.md`.

## 5. Test the machine

Run `checklists/live-test.md`. It does an end-to-end check of the install, the scripts, the MCP server and Claude
Code. Its "Remediate a failure" section is also the procedure for each problem that occurs during setup. Record the
problem. Decide if it is a machine problem or a playbook problem. Repair it. Do the step again. That section also
gives the known failures and their repairs.

## 6. Local model (only where it runs)
For a smaller model or a different context size, use the [hardware profiles and benchmark](../decisions/local-model-strategy.md) instead of the 14B example.

Download the model in LM Studio. Then load it with a set context length. This command works from any folder:

```powershell
lms load qwen/qwen2.5-coder-14b --context-length 16384 -y
```

## Optional
You do not need this section. A shared location for installers (if you use more than one device) and CI on your own
machines are in [optional setups](../decisions/optional-setups.md).

## Keep machines in step

1. Change the playbook on one machine.
2. Push the change through a pull request.
3. On each other machine, run these commands. They work from any folder:

```powershell
Set-Location ~/github/ai-playbook
git pull
./scripts/install.ps1
```

Change `~/.claude/CLAUDE.md` and the `/new-project` command in the `home/` folder of the playbook. Do not change them in
`~/.claude/`. If you do, the next install overwrites the change (it keeps a `.bak-<date-time>` copy).
After a pull, sync a project again to give it the new rules: `checklists/project-setup.md`.

## Platform notes that have already cost time

- **Use `pwsh`, never Windows PowerShell 5.1.** Version 5.1 writes a BOM with `Set-Content -Encoding utf8`. It
  removes empty arguments. It also damages embedded double quotes that it sends to native programs. If you must write
  a file from 5.1, use `[IO.File]::WriteAllText(path, text, (New-Object Text.UTF8Encoding $false))` with a full path.
- **Send long text to programs through files** (`gh pr create --body-file`, `git commit -F`), not inline, on every OS.
- **`cmd.exe` does not understand `~`.** On Windows, use `pwsh` (or Git Bash).
- **Line endings:** the `.gitattributes` file of the repo keeps `*.sh` files LF on every checkout. Do not change the Git
  `core.autocrlf` setting from the installer default.
- **macOS on Apple silicon:** Docker images must have an `arm64` build. If not, the service must set
  `platform: linux/amd64` in `compose.yaml` (slower). When you pin a new image, examine this.
- **Headless Linux host:** LM Studio needs a desktop. Do not use the local model there. Claude Code, Docker and the
  checks work the same.
