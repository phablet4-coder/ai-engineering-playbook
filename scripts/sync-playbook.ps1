# Usage: pwsh ~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project folder>
param([Parameter(Mandatory=$true)][string]$Target)

$ErrorActionPreference = "Stop"
# git describe failing (no tags, not a clone) is handled below; a profile must not turn it into an error.
$PSNativeCommandUseErrorActionPreference = $false
# A leading ~ is the home folder on every OS (some shells pass it through unexpanded).
if ($Target -match '^~([\\/]|$)') { $Target = Join-Path $HOME ($Target.Substring(1).TrimStart([char[]]'\/').Replace('\', '/')) }
$Playbook = Split-Path -Parent $PSScriptRoot
# Full path without wildcard handling, so a folder name with [ or ] works.
$Target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Target)
[void][IO.Directory]::CreateDirectory($Target)
$Dest = Join-Path $Target ".ai"
[void][IO.Directory]::CreateDirectory((Join-Path $Dest "tasks"))

# Copies every playbook file into .ai/, overwriting older copies. Files that exist only in the project (the project
# profile, exception decisions, tasks, HANDOFF.md) are never deleted or overwritten.
# Folders with these names are skipped at any depth. The playbook's own root-only folders are skipped too: mcp/ (the
# MCP server runs from the playbook clone), home/ (the files install.ps1 puts in ~/.claude) and .github/ (the
# playbook's own CI; projects copy templates/github/ instead). Only the root README.md and .gitignore are skipped, so
# standards/README.md is synced.
$SkipDirNames = @("tasks", "scripts", ".git", "node_modules")
$SkipRootDirs = @("mcp", "home", ".github")
$SkipRootFiles = @("README.md", ".gitignore")
# OS clutter that can sit in a clone (Finder, Explorer) is never copied.
$SkipFileNames = @(".DS_Store", "Thumbs.db", "desktop.ini")

function Copy-PlaybookDir([string]$From, [string]$To, [bool]$IsRoot) {
    foreach ($item in (Get-ChildItem -LiteralPath $From -Force)) {
        $target = Join-Path $To $item.Name
        if ($item.PSIsContainer) {
            if ($SkipDirNames -contains $item.Name) { continue }
            if ($IsRoot -and $SkipRootDirs -contains $item.Name) { continue }
            [void][IO.Directory]::CreateDirectory($target)
            Copy-PlaybookDir $item.FullName $target $false
        } else {
            if ($SkipFileNames -contains $item.Name) { continue }
            if ($IsRoot -and ($SkipRootFiles -contains $item.Name -or $item.Name -eq "HANDOFF.md")) { continue }
            Copy-Item -LiteralPath $item.FullName -Destination $target -Force
        }
    }
}
Copy-PlaybookDir $Playbook $Dest $true

$Version = git -C $Playbook describe --tags --always 2>$null
if (-not $Version) { $Version = "untagged" }
Set-Content -LiteralPath (Join-Path $Dest "PLAYBOOK_VERSION") -Value $Version

$ClaudeMd = Join-Path $Target "CLAUDE.md"
if (-not (Test-Path -LiteralPath $ClaudeMd)) {
@"
Read .ai/AGENTS.md for the rules the local model follows.
As the reviewer: read .ai/tasks/<id>.md and .ai/HANDOFF.md first, then the diff.
Check the HANDOFF claims against the real test output before trusting them.
"@ | Set-Content -LiteralPath $ClaudeMd
}
# Bionic (LM Studio's agent app) loads AGENTS.md from the working directory root.
# Antigravity loads a root AGENTS.md too, so this file only routes each agent to its own rules.
$AgentsMd = Join-Path $Target "AGENTS.md"
if (-not (Test-Path -LiteralPath $AgentsMd)) {
@"
Which agent are you?
- Local model (Bionic or another LM Studio harness): you are the scaffolder. Read .ai/AGENTS.md now and follow it.
- Antigravity: you are the refiner. Follow GEMINI.md.
- Claude Code: you are the reviewer. Follow CLAUDE.md.
"@ | Set-Content -LiteralPath $AgentsMd
}

# Aider drives the local model. Edit the test command in the new file to fit the project.
$AiderConf = Join-Path $Target ".aider.conf.yml"
if (-not (Test-Path -LiteralPath $AiderConf)) {
    Copy-Item -LiteralPath (Join-Path $Playbook "templates/aider.conf.yml") -Destination $AiderConf
}

# Antigravity (agy) loads GEMINI.md from the repo root.
$GeminiMd = Join-Path $Target "GEMINI.md"
if (-not (Test-Path -LiteralPath $GeminiMd)) {
@"
You are the refiner. The local model scaffolded this work and Claude Code reviews it after you.
Read .ai/decisions/tool-roles.md, then .ai/tasks/<id>.md and .ai/HANDOFF.md, then the diff.
Work on branch refine/<id>. Never commit to main. Run the tests in Docker before you claim they pass.
Update .ai/HANDOFF.md with what you changed and what is still open.
"@ | Set-Content -LiteralPath $GeminiMd
}
Write-Host "Synced playbook $Version to $Dest"
