# Usage: pwsh ~/github/ai-playbook/scripts/sync-playbook.ps1 -Target <project folder>
param([Parameter(Mandatory=$true)][string]$Target)

$ErrorActionPreference = "Stop"
# Check Git exit codes explicitly, including when a profile changes native error handling.
$PSNativeCommandUseErrorActionPreference = $false
# A leading ~ is the home folder on every OS (some shells pass it through unexpanded).
if ($Target -match '^~([\\/]|$)') { $Target = Join-Path $HOME ($Target.Substring(1).TrimStart([char[]]'\/').Replace('\', '/')) }
$Playbook = Split-Path -Parent $PSScriptRoot
$gitRoot = & git -C $Playbook rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -ne 0 -or -not $gitRoot -or [IO.Path]::GetFullPath($gitRoot) -ne $Playbook) {
    throw 'Run sync from a Git checkout of the playbook.'
}
$index = (& git -C $Playbook ls-files --stage -z) -join "`n"
if ($LASTEXITCODE -ne 0) { throw 'Could not list the tracked playbook files.' }
$TrackedFiles = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$TrackedDirs = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
foreach ($entry in ($index -split "`0")) {
    # Stage 0 and regular files only. Git also tracks links and submodules.
    if ($entry -notmatch '\A100(?:644|755) [0-9a-f]+ 0\t([\s\S]+)\z') { continue }
    $path = $Matches[1]
    [void]$TrackedFiles.Add($path)
    while ($path.Contains('/')) {
        $path = $path.Substring(0, $path.LastIndexOf('/'))
        if (-not $TrackedDirs.Add($path)) { break }
    }
}
# Full path without wildcard handling, so a folder name with [ or ] works.
$Target = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Target)
[void][IO.Directory]::CreateDirectory($Target)
$Dest = Join-Path $Target ".ai"
function Assert-NoLink([string]$Path) {
    $item = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($item -and ($item.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Sync cannot use a linked path: $Path"
    }
}
Assert-NoLink $Dest
Assert-NoLink (Join-Path $Dest 'tasks')
[void][IO.Directory]::CreateDirectory((Join-Path $Dest 'tasks'))

# Copy the tracked working files in the parts of the playbook that belong in projects.
# Keep project records such as profiles, tasks, exceptions and handoffs in place.
$BaseDirs = @('agents', 'checklists', 'core', 'decisions', 'skills', 'stacks', 'standards', 'templates', 'tools')
$BaseFiles = @('AGENTS.md', 'LICENSE')
$SkipDirNames = @("tasks", "scripts", ".git", "node_modules")
$SkipFileNames = @(".DS_Store", "Thumbs.db", "desktop.ini")

function Copy-PlaybookDir([string]$From, [string]$To, [string]$Prefix = '') {
    foreach ($item in (Get-ChildItem -LiteralPath $From -Force)) {
        if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
        $rel = "$Prefix$($item.Name)"
        $target = Join-Path $To $item.Name
        if ($item.PSIsContainer) {
            if (-not $TrackedDirs.Contains($rel) -or $item.Name -in $SkipDirNames -or $rel -eq 'templates/org') { continue }
            if (-not $Prefix -and $item.Name -notin $BaseDirs) { continue }
            Assert-NoLink $target
            [void][IO.Directory]::CreateDirectory($target)
            Copy-PlaybookDir $item.FullName $target "$rel/"
        } else {
            if (-not $TrackedFiles.Contains($rel) -or $item.Name -in $SkipFileNames) { continue }
            if (-not $Prefix -and $item.Name -notin $BaseFiles) { continue }
            Assert-NoLink $target
            Copy-Item -LiteralPath $item.FullName -Destination $target -Force
        }
    }
}
Copy-PlaybookDir $Playbook $Dest

# An organization playbook (org/org.json, see org/README.md) lays its own files over the base copy. Its standards
# replace the example standards completely, so a project never holds another organization's files; every other folder
# under org/ (checklists/, templates/, stacks/ and so on) adds or replaces files of the same name. org/home/ (for
# install.ps1), org/tests/ and the files the scripts read (org.json, checks.ps1, retrofit.json, check-host-org.sh) stay in the
# playbook.
$OrgDir = Join-Path $Playbook "org"
# PLAYBOOK_IGNORE_ORG=1 (the test suites) syncs as the base playbook would.
if ($env:PLAYBOOK_IGNORE_ORG -ne "1" -and $TrackedFiles.Contains('org/org.json') -and
    (Test-Path -LiteralPath (Join-Path $OrgDir 'org.json') -PathType Leaf)) {
    Assert-NoLink $OrgDir
    foreach ($dir in (Get-ChildItem -LiteralPath $OrgDir -Directory -Force)) {
        if ($dir.Name -in @("home", "tests") -or $SkipDirNames -contains $dir.Name) { continue }
        $rel = "org/$($dir.Name)"
        if (-not $TrackedDirs.Contains($rel) -or ($dir.Attributes -band [IO.FileAttributes]::ReparsePoint)) { continue }
        $to = Join-Path $Dest $dir.Name
        Assert-NoLink $to
        if ($dir.Name -eq "standards") {
            # .ai/standards/ belongs to the playbook (project files live in .ai/decisions/), so it is safe to clear.
            if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Recurse -Force }
        }
        [void][IO.Directory]::CreateDirectory($to)
        Copy-PlaybookDir $dir.FullName $to "$rel/"
    }
}

$Version = git -C $Playbook describe --tags --always 2>$null
if (-not $Version) { $Version = "untagged" }
Assert-NoLink (Join-Path $Dest 'PLAYBOOK_VERSION')
Set-Content -LiteralPath (Join-Path $Dest "PLAYBOOK_VERSION") -Value $Version
# Which playbook this project follows: the clone's folder name (for example ai-playbook-myorg). Tools and the global
# CLAUDE.md use it to find the right playbook when a machine has more than one.
Assert-NoLink (Join-Path $Dest 'PLAYBOOK_NAME')
Set-Content -LiteralPath (Join-Path $Dest "PLAYBOOK_NAME") -Value (Split-Path -Leaf $Playbook)

$ClaudeMd = Join-Path $Target "CLAUDE.md"
if (-not (Test-Path -LiteralPath $ClaudeMd)) {
@"
Read .ai/AGENTS.md for the rules the local model follows.
As the reviewer: read .ai/tasks/<id>.md and .ai/HANDOFF.md first, then the diff.
Check the HANDOFF claims against the real test output before trusting them.
"@ | Set-Content -LiteralPath $ClaudeMd
}
# Bionic (LM Studio's agent app) loads AGENTS.md from the working directory root.
# Codex and Antigravity also load this file. Route each agent to its role.
$AgentsMd = Join-Path $Target "AGENTS.md"
if (-not (Test-Path -LiteralPath $AgentsMd)) {
@"
Which agent are you?
- Local model (Bionic or another LM Studio harness): you are the scaffolder. Read .ai/AGENTS.md now and follow it.
- Antigravity: you are the refiner. Follow GEMINI.md.
- Claude Code: you are the reviewer. Follow CLAUDE.md.
- Codex: you review designs before implementation. Follow .ai/checklists/design-review.md.
"@ | Set-Content -LiteralPath $AgentsMd
}

# Aider drives the local model. Edit the test command in the new file to fit the project.
$AiderConf = Join-Path $Target ".aider.conf.yml"
if (-not (Test-Path -LiteralPath $AiderConf) -and $TrackedFiles.Contains('templates/aider.conf.yml')) {
    $aiderTemplate = Join-Path $Playbook 'templates/aider.conf.yml'
    Assert-NoLink (Join-Path $Playbook 'templates')
    Assert-NoLink $aiderTemplate
    Assert-NoLink $AiderConf
    Copy-Item -LiteralPath $aiderTemplate -Destination $AiderConf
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
