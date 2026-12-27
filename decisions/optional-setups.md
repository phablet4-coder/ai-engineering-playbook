# Optional setups

These two items are suggestions. No part of the playbook needs them. If you do not want one, ignore it: you do not have
to set, remove or turn off anything.

## Keep installers in a shared location
**Think about this if** you develop on more than one device, and your builds make files that you give to people (for
example `.msi`, `.exe` or `.dmg`). Then each device can get each build.

Choose a location that all your devices can get to. Examples: a folder that a sync service copies (Google Drive,
OneDrive, Dropbox, Syncthing), a share on a NAS or file server, or a release on a private Git repository. The playbook
does not prefer one of these.

Habits that prevent problems:
- One folder for each version: `<location>/<project>/<version>/`. Never write over a version that is there.
- Put a `SHA256SUMS.txt` file with the installers. After the copy, compare the checksums.
- Add a short note: the device, the branch and the commit of the build.
- Keep the location private. Never put secrets, signing keys or `.env` files in it.

To make Claude Code do this after each build, use the example at the end of `home/CLAUDE.md` in your clone.

## Run CI on your own machines
The playbook supplies a GitHub Actions workflow (`templates/github/security-scan.yml`). That is sufficient, and it is
the default. **Think about local or self-hosted CI if** you want your builds on your own hardware, you need a tool or a
device that hosted machines do not have, or the cost or the queue of hosted CI is a problem.

| Option | What it is | Know this first |
|---|---|---|
| [GitHub self-hosted runner](https://docs.github.com/en/actions/concepts/runners/self-hosted-runners) | Your machine runs your GitHub Actions workflows | The smallest change: you change `runs-on`. Check the current billing terms of GitHub |
| [Woodpecker CI](https://woodpecker-ci.org/) | An open source CI server that you host. It works with GitHub repositories and reports the status on pull requests | It uses its own pipeline files, not GitHub Actions files. GitHub sends webhooks to your server, thus the server must be reachable |
| [Forgejo Actions](https://forgejo.org/docs/latest/user/actions/) or [Gitea Actions](https://docs.gitea.com/usage/actions/overview) | CI that is part of a Git server that you host | Think about these if you also host your Git there. The syntax is near to GitHub Actions, but not the same |
| [act](https://nektosact.com/) | A command that runs GitHub Actions workflows on your computer in Docker | It is not a CI server. Some workflow features do not work |

Before you use one:
- **Public repository:** GitHub tells you not to use self-hosted runners for public repositories, because a pull request
  from a stranger can run code on your machine ([secure use](https://docs.github.com/en/actions/reference/security/secure-use)).
  Think about the same risk with each tool in the table.
- **The security scan** (`checklists/security.md`) needs `pwsh`, Git and Docker, and it mounts the project folder into
  containers. Run it directly on the machine (for example, a self-hosted runner that is not in a container, or the
  local backend of Woodpecker). A job that itself runs in a container can give the scanners an empty or wrong folder. If
  you do that, make sure that the scan reads your files.
- A job that can use Docker has wide control of its machine. Use a machine that holds no personal data or secrets.
- The checks stay the same. Local CI changes only the place where they run.
