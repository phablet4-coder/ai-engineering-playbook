<!-- Your global Claude Code instructions. install.ps1 copies this file to ~/.claude/CLAUDE.md. It is written in your
voice ("my projects", "ask me"), because you are the one telling Claude Code how you work. Edit it in the playbook
before you install: drop the tools you don't use (see decisions/tool-roles.md, "Running with fewer tools") and set
<owner>/<repo> below. -->

# How my projects are built

Claude Code writes tasks and acceptance tests. Codex reviews risky designs before implementation. A local model (LM Studio, driven by Aider) scaffolds, then Antigravity (`agy`) refines. Claude Code reviews the diff and runs the security check before a pull request opens. See `decisions/tool-roles.md`.

The rules, templates and setup steps live in the playbook clone at `~/github/ai-playbook` (GitHub: `<owner>/<repo>`). `~` is the home folder on every OS: `C:\Users\<me>` on Windows, `/Users/<me>` on macOS, `/home/<me>` on Linux. This file is installed from the playbook's `home/CLAUDE.md` by `scripts/install.ps1`; change it there, not here.

An organization can have its own playbook, cloned beside it as `~/github/ai-playbook-<org>`. A project follows the playbook named in its `.ai/PLAYBOOK_NAME` (no such file: `ai-playbook`). Below, `~/github/ai-playbook` means that project's playbook folder: in a project whose `.ai/PLAYBOOK_NAME` says `ai-playbook-acme`, read it as `~/github/ai-playbook-acme`. A project with no `.ai/PLAYBOOK_NAME` yet (a new one) uses the playbook of the organization that owns it: if only one playbook is cloned on this machine, that one; if several, ask me which. Never use one organization's playbook for another organization's project.

- Starting a new project or setting up an existing one: read and follow `~/github/ai-playbook/checklists/project-setup.md`.
- Setting up a machine, or a tool is missing: `~/github/ai-playbook/checklists/machine-setup.md`.
- Apps owned by an organization: follow the project's `.ai/standards/README.md` (its organization's decision tree). It wins over the generic stack files where they differ.
- In a project that has a `.ai/` folder: read the project's `CLAUDE.md` and `.ai/decisions/tool-roles.md` before working.
- Branch first, then commit. Ask before pushing, opening a pull request or merging.
- Before any pull request or version build (a release, a tag, an app store or TestFlight build, a deploy): run the full security check in `~/github/ai-playbook/checklists/security.md`, "Before every pull request or version build", in every project, with or without a `.ai/` folder. Don't open the pull request or start the build until it passes, or I have accepted each remaining finding.
- Playbook scripts are PowerShell 7: run them with `pwsh` on every OS, never Windows PowerShell 5.1.
- When you give me a command to run myself (aider, docker, git, anything), always say which folder to run it from: start the command block with `cd <full path>`, or say it works from any folder. Give paths as `~/github/...` with forward slashes so the same command works on Windows, macOS and Linux.

<!-- Optional. Only if you develop on more than one device and your builds make installers: move the line below out of
this comment and put your own location in it. Claude Code does not read a line that stays in a comment, so you can
ignore this. More in decisions/optional-setups.md, which also has options for CI on your own machines.

- After a build that makes an installer or program to give to other people, copy it to `<your shared location>/<repo>/<version>/`. Never write over a version. Put `SHA256SUMS.txt` with it and compare after the copy. If you cannot get to the location, tell me.
-->
