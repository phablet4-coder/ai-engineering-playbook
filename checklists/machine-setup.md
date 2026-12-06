# Machine setup (Windows, macOS, Linux)

Follow this once per machine. Every machine ends up the same: the same tools on PATH, the playbook cloned at
**`~/github/ai-playbook`**, and the same files in `~/.claude/`. GitHub is the source: a machine gets the playbook by
cloning it and updates it by pulling. Nothing in a project depends on which OS it was set up on.

`~` is your home folder: `C:\Users\<you>` on Windows, `/Users/<you>` on macOS, `/home/<you>` on Linux. Use forward
slashes in paths; PowerShell 7, Git and Docker accept them on Windows too.

Run the commands in **PowerShell 7** (`pwsh`) on every OS, so they read the same everywhere. On Windows that is the
"PowerShell 7" app or `pwsh` in Windows Terminal, not "Windows PowerShell" (5.1). Install `pwsh` first (step 1).

**macOS and Linux shortcut:** `scripts/bootstrap.sh` does steps 1 to 4 in one go, in bash (a new machine may not have
`pwsh` yet). It checks every tool and prints how to install what is missing (`--install` installs them; Homebrew on
macOS), checks Docker and the GitHub sign-in, clones the playbook to `~/github/ai-playbook` and any project repos you
name, then runs `install.ps1 -RegisterMcp -SecurityAudit`. It is safe to run again. Works from any folder:
`bash bootstrap.sh --install my-project`. Then do step 5.

## 1. Install the tools

Which machines need what:

| Tool | Why | Needed on |
|---|---|---|
| Git | Everything is a Git repo | Every machine |
| GitHub CLI (`gh`) | Clone the private repos, pull requests | Every machine |
| PowerShell 7 (`pwsh`) | The playbook scripts and the Aider test wrapper | Every machine |
| Docker | Every project runs and tests in Docker; the security scan and probe run their tools in it | Every machine |
| Node.js 20 or later | The playbook MCP server (`mcp/`) | Every machine that runs Claude Code |
| Claude Code (`claude`) | Writes tasks and tests, reviews | Every machine you work on |
| Aider (`aider`) | Drives the local model | Machines that run the local model |
| LM Studio and `lms` | Runs the local model | Machines that run the local model (needs a desktop) |
| Antigravity (`agy`) | Refines | Machines you refine on |

How to install them. Use the tool's own install page if a command here has stopped working.

| Tool | Windows (winget) | macOS (Homebrew) | Linux (Ubuntu or Debian) |
|---|---|---|---|
| Git | `winget install --id Git.Git -e` | `brew install git` | `sudo apt install git` |
| GitHub CLI | `winget install --id GitHub.cli -e` | `brew install gh` | The apt repository on [cli.github.com](https://github.com/cli/cli/blob/trunk/docs/install_linux.md) |
| PowerShell 7 | `winget install --id Microsoft.PowerShell -e` | `brew install powershell` (the formula; the old cask is deprecated: if you have it, `brew uninstall --cask powershell` first) | Microsoft's page for [Ubuntu](https://learn.microsoft.com/powershell/scripting/install/install-ubuntu) or [Debian](https://learn.microsoft.com/powershell/scripting/install/install-debian). On Ubuntu, `sudo snap install powershell --classic` also works |
| Docker | `winget install --id Docker.DockerDesktop -e` | `brew install --cask docker-desktop` | Docker Engine with the compose plugin, from [docs.docker.com/engine/install](https://docs.docker.com/engine/install/) |
| Node.js | `winget install --id OpenJS.NodeJS.LTS -e` | `brew install node` | [nodejs.org/en/download](https://nodejs.org/en/download) (nvm or the NodeSource packages) |
| Claude Code | `irm https://claude.ai/install.ps1 \| iex` | `curl -fsSL https://claude.ai/install.sh \| bash` | `curl -fsSL https://claude.ai/install.sh \| bash` |
| Aider | `irm https://aider.chat/install.ps1 \| iex` | `curl -LsSf https://aider.chat/install.sh \| sh` | `curl -LsSf https://aider.chat/install.sh \| sh` |
| LM Studio | `winget install --id ElementLabs.LMStudio -e` | `brew install --cask lm-studio` | The AppImage from [lmstudio.ai](https://lmstudio.ai) |
| Antigravity | Google's Antigravity download page | Google's Antigravity download page | Google's Antigravity download page |

After installing:
- Open a new terminal so PATH changes take effect.
- `lms` comes with LM Studio. If `lms` is not found, start LM Studio once, then run `~/.lmstudio/bin/lms bootstrap`.
- Aider's installer puts `aider` in `~/.local/bin`. If `aider` is not found, add that folder to PATH.
- Check that `agy --version` works. If not, add Antigravity's `bin` folder to PATH.
- Linux: let your user run Docker without sudo with `sudo usermod -aG docker $env:USER` (in `pwsh`; in bash it is `$USER`), then log out and back in.
- Windows: make PowerShell 7 the default in Windows Terminal: click the down arrow (˅) to the right of the tabs, then
  Settings (or press Ctrl and the comma key), Startup, Default profile, **PowerShell** (runs `pwsh.exe`; not
  "Windows PowerShell"), Save. If it is not listed, close every Terminal window and reopen Terminal (it looks for new
  shells only when it starts; winget installs PowerShell 7 as an app package, so it is not under `C:\Program Files`).
  Still not listed: Settings, + Add a new profile, New empty profile, Name `PowerShell 7`, Command line `pwsh.exe`,
  Save, then pick it as the default profile. No tab bar means
  the old console window, not Windows Terminal: open "Terminal" from Start (install it with
  `winget install --id Microsoft.WindowsTerminal -e` if it is missing).
- Windows: PowerShell 7 runs local scripts out of the box (its policy is RemoteSigned). If it says running scripts is
  disabled, run `Set-ExecutionPolicy -Scope CurrentUser RemoteSigned` once.
- The host needs no Python or PHP. Projects run them in Docker.
- Security tools (`checklists/security.md`, "What you need"): nothing to install. The scan and the probe download their pinned Docker images the first time they run, about 4.5 GB in all (OWASP ZAP is about 3.5 GB of it). Keep that much disk free for Docker. On Linux, use Docker Engine 20.10 or later.

## 2. Sign in

Works from any folder:

```powershell
gh auth login
claude          # first run asks you to sign in; /exit afterwards
docker info     # Docker Desktop must be running on Windows and macOS
```

## 3. Clone the playbook

Works from any folder. Clone it with `gh` into a folder named `ai-playbook`, whatever the repository is called on GitHub:

```powershell
New-Item -ItemType Directory -Force ~/github | Out-Null
Set-Location ~/github
gh repo clone <owner>/<repo> ai-playbook
```

Put your other project clones in `~/github/` too. The docs use `~/github/<repo>` for them.

An organization playbook (`templates/org/README.md`) is cloned beside it as `ai-playbook-<id>`, the id in its
`org/org.json`, for example `gh repo clone <owner>/<org-repo> ai-playbook-acme`. Run its `scripts/install.ps1` too: it
adds the organization's lines to the global `CLAUDE.md` and registers its own MCP server (`ai-playbook-acme`), next
to the others.

## 4. Install the Claude Code files

Works from any folder:

```powershell
~/github/ai-playbook/scripts/install.ps1 -RegisterMcp -SecurityAudit
```

It checks the clone is at `~/github/ai-playbook`, copies `home/` into `~/.claude/` (the global `CLAUDE.md` and the
`/new-project` command; a changed file is backed up first), lists the tools it finds and the ones that are missing,
with `-RegisterMcp` installs the MCP server's packages and registers it with Claude Code, and with `-SecurityAudit`
installs Cloudflare's security-audit skill at a reviewed commit (`checklists/security.md`). Install whatever it reports
missing and run it again until the list is complete. Other MCP clients (Antigravity, LM Studio): `mcp/README.md`.

## 5. Test the machine

Run `checklists/live-test.md`. It checks the install, the scripts, the MCP server and Claude Code end to end. Its
"Remediate a failure" section is the process for anything that goes wrong during setup too: record it, decide
whether it is a machine or a playbook problem, fix it, re-run the step. Known failures and their fixes are listed there.

## 6. Local model (only where it runs)

Download the model in LM Studio, then load it with a set context length. Works from any folder:

```powershell
lms load qwen/qwen2.5-coder-14b --context-length 16384 -y
```

## Keep machines in step

Change the playbook on one machine, push it through a pull request, then on each other machine. Works from any folder:

```powershell
Set-Location ~/github/ai-playbook
git pull
./scripts/install.ps1
```

Change `~/.claude/CLAUDE.md` and the `/new-project` command in the playbook's `home/` folder, never in `~/.claude/`,
or the next install overwrites the change (it keeps a `.bak-<date-time>` copy).
After a pull, re-sync a project to give it the new rules: `checklists/project-setup.md`.

## Platform notes that have already cost time

- **Use `pwsh`, never Windows PowerShell 5.1.** 5.1 writes a BOM with `Set-Content -Encoding utf8`, drops empty
  arguments and mangles embedded double quotes passed to native programs. If you must write a file from 5.1, use
  `[IO.File]::WriteAllText(path, text, (New-Object Text.UTF8Encoding $false))` with a full path.
- **Pass long text to programs through files** (`gh pr create --body-file`, `git commit -F`), not inline, on every OS.
- **`cmd.exe` does not understand `~`.** Use `pwsh` (or Git Bash) on Windows.
- **Line endings:** the repo's `.gitattributes` keeps `*.sh` files LF on every checkout. Leave Git's `core.autocrlf` at
  the installer's default.
- **macOS on Apple silicon:** Docker images must have an `arm64` build, or the service must set `platform: linux/amd64`
  in `compose.yaml` (slower). Check this when you pin a new image.
- **Headless Linux host:** LM Studio needs a desktop. Skip the local model there; Claude Code, Docker and the checks
  work the same.
