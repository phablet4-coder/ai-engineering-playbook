# Security checks

## Before every pull request or version build

Core rule 21. A version build is a release, a tag, an app store or TestFlight build, or a deploy. Claude Code or Antigravity does this, from the project folder. The local model never does it.

1. **Tests:** run the project's test command (CLAUDE.md, "This project"). It must exit 0.
2. **Scan:** with Docker running, run `pwsh .ai/tools/security-scan.ps1`. It must exit 0.
   - If the project has no `.ai/tools/`, run `pwsh ~/github/ai-playbook/tools/security-scan.ps1 -Path .`.
   - Fix what fails (part 1 below).
   - For a false alarm, propose an entry in `.security-accepted.json` with its reason, and `approvedBy` and `approvedOn` empty. Only the user fills those in. Never fill them in yourself.
3. **Review the diff:**
   - Claude Code runs `/security-review`.
   - Antigravity reviews as security auditor, if the project's GEMINI.md gives it that role.
   - Record each finding as fixed, won't fix (with the reason) or follow-up.
4. **Version builds only, the deep audit:**
   - The last audit (part 3) must be under 3 months old.
   - It must have no open critical or high finding.
   - Otherwise run a `quick` audit, at least on what changed since the last one, and fix critical and high first.
5. **Report** it in the pull request description (or in the release notes for a build):
   - the scan result line for each part, with the date
   - the review summary
   - the audit date and run number

   Never paste the full reports: they describe real weaknesses.
6. **If a step cannot run**, stop. Say which step and why (for example "Docker is not running"), and do not open the pull request or start the build. A skipped step is never a pass (core rule 12).

## The tools and where they come from

| Tool | Used for | Source | Version |
|---|---|---|---|
| gitleaks | Secrets in git history | https://github.com/gitleaks/gitleaks | `ghcr.io/gitleaks/gitleaks:v8.30.1` |
| osv-scanner (Google) | Vulnerable dependencies, every ecosystem | https://github.com/google/osv-scanner | `ghcr.io/google/osv-scanner:v2.7.1` |
| semgrep | Unsafe code patterns, `p/default` rules | https://github.com/semgrep/semgrep | `semgrep/semgrep:1.188.0` |
| security-audit skill (Cloudflare) | Deep audit with independent verification | https://github.com/cloudflare/security-audit-skill | commit `c1c8a8c`, pinned in `scripts/install.ps1` |
| `/security-review` | Claude Code's review of the diff | Built into Claude Code | |
| actions/checkout | The CI workflow's checkout | https://github.com/actions/checkout | v7.0.1, pinned by commit |

The images are pinned in `tools/security-scan.ps1`, and the skill in `scripts/install.ps1`. To move one, read what changed, update the pin in a pull request, and run the scan on two projects.

MCP servers that help when writing code, though they are not security checks: `decisions/mcp-servers.md` (Microsoft Learn, AWS Knowledge, Azure pricing, the Docker MCP Toolkit). Suggested but not adopted yet:
- Context7, for current library docs
- Playwright (Microsoft), for checking a web page in a headless browser
- the Bicep schemas in the Azure MCP Server

## The three layers

Three layers, from cheapest to deepest. The first two run on every change. The third runs before a release.

| Layer | What | When | Who |
|---|---|---|---|
| 1. Scan | `.ai/tools/security-scan.ps1`: secrets (gitleaks), dependencies (osv-scanner), code patterns (semgrep) | Before every pull request, and in GitHub Actions on every pull request, every push to `main` and every Monday | Claude Code runs it; CI repeats it |
| 2. Review | Claude Code's security review of the diff, and in projects where `GEMINI.md` says so, Antigravity as security auditor | Every pull request | Claude Code, Antigravity |
| 3. Audit | Cloudflare's `security-audit` skill: a whole-repo audit where a second agent tries to disprove every finding | Before a major release, after large auth or payment changes, about every quarter for a live app | Claude Code, on request |

The local model takes no part in any of them, and never gets a security fix (`decisions/tool-roles.md`).

## 1. The scan

From the project folder, in `pwsh`, with Docker running:

```powershell
pwsh .ai/tools/security-scan.ps1
```

| Part | Tool (pinned) | Fails on | Reported only |
|---|---|---|---|
| `secrets` | gitleaks | Any secret anywhere in git history | |
| `deps` | osv-scanner | A score of 7.0 or more (high, critical) in a package that ships | Lower scores, and dev-only packages |
| `code` | semgrep, `p/default` rules | ERROR | WARNING, INFO |

Exit code 0 means nothing fails, 1 means findings fail, 2 means the scan could not run. `-Only secrets,deps` runs some parts.

- Nothing goes into the repo. The full reports go to a temp folder, and the summary says where. Keep them private: they describe real weaknesses.
- What leaves the machine: package names and versions (to osv.dev), and semgrep's rule download, with metrics off. No source code.
- The images are pinned in the script. To update one, change the tag, run the scan on two projects, and read what changed.

### Set it up in a project
1. Sync the playbook (`scripts/sync-playbook.ps1`) so `.ai/tools/security-scan.ps1` is there.
2. Copy `.ai/templates/github/security-scan.yml` to `.github/workflows/security-scan.yml`.
3. Run the scan. Fix or accept each failing finding (below) until it passes.
4. Add the scan to `CLAUDE.md`, "This project": the command, and the result with the date.

### When it fails
- **A secret:**
  1. If it ever worked, treat it as leaked: revoke it and issue a new one first.
  2. Then remove it from the code.
  3. Rewriting history does not undo a leak, so the revoke step is the one that matters.
  4. A value that is public on purpose, such as a key every browser receives, can be accepted. Say why.
- **A vulnerable package:**
  1. Upgrade it, then run the tests.
  2. If no fix exists, or the vulnerable code path is never used, accept it with that reason and a review date of 3 months or less.
- **A code finding:**
  1. Read the code. If it is real, write a failing test, then fix it, in Claude Code or Antigravity.
  2. If it is a false alarm, accept it and say why.

### Accepting a finding
Write it in `.security-accepted.json` at the project root. Commit the file. Each entry needs every field:

```json
{
  "accepted": [
    {
      "tool": "semgrep",
      "id": "tainted-sql-string",
      "file": "web/admin/pages/rules.php",
      "reason": "The value is cast to int on line 18 before it reaches the query.",
      "approvedBy": "A. Owner",
      "approvedOn": "2026-12-04",
      "reviewBy": "2027-06-04"
    }
  ]
}
```

- `tool`: `gitleaks`, `osv` or `semgrep`.
- `id`:
  - gitleaks: the rule id.
  - osv: the advisory id, a GHSA or CVE number.
  - semgrep: the last part of the rule id.
- `file`: the path as the scan prints it. It is optional for `osv`.
- `package`: for `osv`, the package name. Optional.
- `reviewBy`: at most 6 months away, and 3 for a package. After that date the entry accepts nothing until someone checks it again.
- The scan warns about an entry that matches nothing (fixed, or misspelled). Remove it.
- Only the user approves an entry. An agent proposes one by writing it with `approvedBy` and `approvedOn` empty, plus its reason. The scan treats an incomplete entry as accepting nothing, so it keeps failing until the user reads the reason and fills in both fields.

## 3. The audit (Cloudflare's skill)

Installed per machine by `scripts/install.ps1 -SecurityAudit`, which `scripts/bootstrap.sh` also runs. It goes into `~/.claude/skills/security-audit`, pinned to a reviewed commit.

How to run it, in Claude Code from the project folder:
1. Commit or stash first, so the audit names one commit.
2. Ask for the scope and profile. For example: "Run a full security audit of this repo, quick profile, scoped to sign-in and payments: `<paths>`." Use:
   - `quick` for a first look or one area
   - `standard` for a release
   - `deep` for a live app handling money or sign-in
3. Set a budget for a large repo, for example "at most 30 agents". Every phase uses agents, and a `standard` run on a large repo is expensive.
4. One run finds about half of what repeated runs find (Cloudflare's own figure). Run it again after fixes, and before calling an app clear.

Reports go to `~/security-audit-skill/<repo>/run-<N>/`, outside the repo:
- Keep them there.
- Never commit them, paste them into a pull request, or send them to the local model.
- `REPORT.md` is the summary.
- `NEEDS-VALIDATION.md` lists what source alone could not settle.

Each `confirmed` finding becomes a task:
1. Create `.ai/tasks/<id>-<name>.md`.
2. Write a failing test that shows the problem.
3. Fix it in Claude Code or Antigravity on its own branch.
4. Review it, as for any pull request.

Fix critical and high before the next release.

### Updating the audit skill
`install.ps1` holds the pinned commit. To move it:
1. Read the diff between the pinned commit and the new one in `cloudflare/security-audit-skill`, looking for new network calls, new commands, and instructions to send data anywhere.
2. Change `$AuditSkillCommit` in a pull request that says what changed.
3. Run `install.ps1 -SecurityAudit` on each machine.
