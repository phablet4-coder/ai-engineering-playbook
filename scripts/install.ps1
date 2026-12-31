# Usage: pwsh ~/github/ai-playbook/scripts/install.ps1 [-RegisterMcp] [-SecurityAudit] [-Force] [-ReplaceBase]
#
# Sets up this machine to use the playbook, the same way on Windows, macOS and Linux (checklists/machine-setup.md):
# 1. Checks that the playbook clone is at ~/github/ai-playbook, the one location every doc and command assumes. An
#    organization playbook (org/org.json) belongs at ~/github/ai-playbook-<id> instead, so several sit side by side.
# 2. Copies the files in home/ into ~/.claude/ (the global CLAUDE.md and the /new-project command). A file there that
#    differs is backed up first, as <name>.bak-<date-time>, so nothing is lost. An organization playbook's
#    org/home/CLAUDE.md is added to the global CLAUDE.md as its own marked block; other organizations' blocks stay.
#    When the rest of that file is your own (it no longer starts with the template's header comment), an organization
#    playbook changes only its own block and leaves a command file that differs alone. -ReplaceBase installs its copies
#    anyway.
# 3. Lists the pipeline tools it finds on PATH and the ones that are missing. It installs nothing.
# -RegisterMcp also installs the playbook MCP server's packages (npm ci in mcp/) and registers it with Claude Code for
# every project (claude mcp add --scope user), unless it is already registered. Its name is the clone's folder name
# (ai-playbook, or ai-playbook-<id> for an organization playbook).
# -SecurityAudit also installs Cloudflare's security-audit skill into ~/.claude/skills/security-audit, at the commit pinned
# below (checklists/security.md). A different copy there is moved to ~/.claude/skills-backup/ first.
# -Force installs even when the clone is not at ~/github/ai-playbook (the docs will then point at the wrong folder).
# -ClaudeDir installs into another folder instead of ~/.claude (the tests use it).
# Safe to run again after every git pull. Needs PowerShell 7 (pwsh). Run it from any folder.
param(
    [switch]$RegisterMcp,
    [switch]$SecurityAudit,
    [switch]$Force,
    [switch]$ReplaceBase,
    [string]$ClaudeDir = (Join-Path $HOME '.claude')
)

$ErrorActionPreference = 'Stop'
# Native programs report failure by exit code, checked below; a profile that turns that into an error must not stop us.
$PSNativeCommandUseErrorActionPreference = $false

if ($PSVersionTable.PSVersion.Major -lt 7) {
    $host.UI.WriteErrorLine('Run this with PowerShell 7: pwsh ~/github/ai-playbook/scripts/install.ps1 (see checklists/machine-setup.md).')
    exit 1
}

$Playbook = (Resolve-Path -LiteralPath (Split-Path -Parent $PSScriptRoot)).ProviderPath
$OrgJson = Join-Path $Playbook 'org/org.json'
$OrgId = if (Test-Path -LiteralPath $OrgJson) { ([IO.File]::ReadAllText($OrgJson) | ConvertFrom-Json).id } else { $null }
$FolderName = if ($OrgId) { "ai-playbook-$OrgId" } else { 'ai-playbook' }
$Expected = Join-Path (Join-Path $HOME 'github') $FolderName
# Ask the file system rather than assume its case rules: ~/github/ai-playbook must exist and be this clone.
# On a case-sensitive macOS volume ~/github does not resolve to ~/GitHub, so the Test-Path fails there.
$sameFolder = $false
if (Test-Path -LiteralPath $Expected -PathType Container) {
    $resolved = (Resolve-Path -LiteralPath $Expected).ProviderPath
    $sameFolder = if ($IsLinux) { $resolved -ceq $Playbook } else { $resolved -ieq $Playbook }
}

Write-Output "Playbook: $Playbook"
if (-not $sameFolder) {
    $msg = "The playbook should be at $Expected (~/github/$FolderName), but this clone is at $Playbook. The global CLAUDE.md, /new-project and the projects' .ai/PLAYBOOK_NAME use that folder."
    if (-not $Force) {
        $host.UI.WriteErrorLine("$msg Clone it there, under that folder name whatever the repository is called on GitHub: gh repo clone <owner>/<repo> ~/github/$FolderName (checklists/machine-setup.md, step 3). Or use -Force to install anyway.")
        exit 1
    }
    Write-Warning $msg
}

# ---------- 1. home/ into ~/.claude/ ----------

$HomeSrc = Join-Path $Playbook 'home'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
Write-Output ''
Write-Output "Claude Code files ($ClaudeDir):"
# The global CLAUDE.md is the base file plus one marked block per organization playbook installed on this machine.
function Get-OrgBlocks([string]$Text) { return @([regex]::Matches($Text, '(?s)<!-- org:([a-z0-9]+) start -->.*?<!-- org:\1 end -->') | ForEach-Object { @{ Id = $_.Groups[1].Value; Text = $_.Value } }) }
function Get-BaseText([string]$Text) { return ($Text -replace '(?s)<!-- org:([a-z0-9]+) start -->.*?<!-- org:\1 end -->', '').Trim() }
# An organization playbook's base is a template. A base without the template's header comment is someone's own, and stays.
$claudeMd = Join-Path $ClaudeDir 'CLAUDE.md'
$currentBase = if (Test-Path -LiteralPath $claudeMd -PathType Leaf) { Get-BaseText ([IO.File]::ReadAllText($claudeMd)) } else { '' }
$keepOwn = [bool]$OrgId -and -not $ReplaceBase -and $currentBase -ne '' -and -not $currentBase.StartsWith('<!-- Your global Claude Code instructions')
function Get-ClaudeMd([string]$BaseFile, [string]$Current) {
    $text = if ($keepOwn) { Get-BaseText $Current } else { [IO.File]::ReadAllText($BaseFile).TrimEnd() }
    $blocks = @(Get-OrgBlocks $Current | Where-Object { $_.Id -ne $OrgId })
    $own = Join-Path $Playbook 'org/home/CLAUDE.md'
    if ($OrgId -and (Test-Path -LiteralPath $own)) { $blocks += @{ Id = $OrgId; Text = "<!-- org:$OrgId start -->`n" + [IO.File]::ReadAllText($own).Trim() + "`n<!-- org:$OrgId end -->" } }
    foreach ($b in ($blocks | Sort-Object { $_.Id })) { $text += "`n`n" + $b.Text }
    return $text + "`n"
}

foreach ($file in (Get-ChildItem -LiteralPath $HomeSrc -Recurse -File -Force)) {
    $rel = [IO.Path]::GetRelativePath($HomeSrc, $file.FullName)
    $dest = Join-Path $ClaudeDir $rel
    $destDir = Split-Path -Parent $dest
    if (-not (Test-Path -LiteralPath $destDir -PathType Container)) { New-Item -ItemType Directory -Force -Path $destDir | Out-Null }
    $source = $file.FullName
    if ($keepOwn -and $rel -ne 'CLAUDE.md' -and (Test-Path -LiteralPath $dest -PathType Leaf)) {
        if ((Get-FileHash -LiteralPath $dest).Hash -ne (Get-FileHash -LiteralPath $source).Hash) {
            Write-Output "  kept       $rel (yours differs; -ReplaceBase overwrites it)"
            continue
        }
    }
    if ($rel -eq 'CLAUDE.md') {
        $current = if (Test-Path -LiteralPath $dest -PathType Leaf) { [IO.File]::ReadAllText($dest) } else { '' }
        $source = Join-Path ([IO.Path]::GetTempPath()) ('claude-md-' + [guid]::NewGuid().ToString('N'))
        [IO.File]::WriteAllText($source, (Get-ClaudeMd $file.FullName $current))
    }
    if (Test-Path -LiteralPath $dest -PathType Leaf) {
        if ((Get-FileHash -LiteralPath $dest).Hash -eq (Get-FileHash -LiteralPath $source).Hash) {
            Write-Output "  same       $rel"
            continue
        }
        Copy-Item -LiteralPath $dest -Destination "$dest.bak-$stamp"
        Copy-Item -LiteralPath $source -Destination $dest -Force
        Write-Output "  updated    $rel (old copy: $rel.bak-$stamp)"
    } else {
        Copy-Item -LiteralPath $source -Destination $dest
        Write-Output "  installed  $rel"
    }
}

# ---------- 2. tools on PATH ----------

$tools = [ordered]@{
    git    = 'Git'
    gh     = 'GitHub CLI'
    docker = 'Docker'
    node   = 'Node.js (the playbook MCP server)'
    claude = 'Claude Code'
    aider  = 'Aider (drives the local model)'
    lms    = 'LM Studio CLI'
    agy    = 'Antigravity CLI'
}
$missing = @()
Write-Output ''
Write-Output 'Tools on PATH:'
foreach ($name in $tools.Keys) {
    $cmd = Get-Command $name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmd) { Write-Output ("  found      {0,-7} {1}" -f $name, $cmd.Source) }
    else { Write-Output ("  MISSING    {0,-7} {1}" -f $name, $tools[$name]); $missing += $name }
}
if ($missing.Count -gt 0) {
    Write-Output "  Install the missing tools with checklists/machine-setup.md, then run this script again."
}

# ---------- 3. optional: the playbook MCP server ----------

if ($RegisterMcp) {
    Write-Output ''
    Write-Output 'Playbook MCP server:'
    if (-not (Get-Command node -ErrorAction SilentlyContinue) -or -not (Get-Command npm -ErrorAction SilentlyContinue)) {
        Write-Output '  skipped: Node.js and npm are needed (checklists/machine-setup.md).'
    } else {
        Push-Location (Join-Path $Playbook 'mcp')
        try { npm ci --no-audit --no-fund | Out-Null; if ($LASTEXITCODE -ne 0) { throw "npm ci failed with code $LASTEXITCODE" } }
        finally { Pop-Location }
        Write-Output '  packages installed (npm ci)'
        if (-not (Get-Command claude -ErrorAction SilentlyContinue)) {
            Write-Output '  not registered: Claude Code (claude) is not on PATH.'
        } else {
            $null = claude mcp get $FolderName 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Output "  already registered with Claude Code (claude mcp get $FolderName)"
            } else {
                $server = Join-Path (Join-Path $Playbook 'mcp') 'server.js'
                # '--' quoted: an npm-installed claude is a .ps1 shim, and PowerShell would swallow a bare --.
                claude mcp add --scope user $FolderName '--' node $server
                if ($LASTEXITCODE -ne 0) { throw "claude mcp add failed with code $LASTEXITCODE" }
                Write-Output "  registered with Claude Code: node $server"
            }
        }
    }
}

# ---------- 4. optional: Cloudflare's security-audit skill ----------

# Reviewed on 2026-12-04: reads source, writes reports outside the repo, no network calls, runs target code only in a
# sandbox. Change this commit only after reading the diff (checklists/security.md, "Updating the audit skill").
$AuditSkillRepo = 'https://github.com/cloudflare/security-audit-skill.git'
$AuditSkillCommit = 'c1c8a8c1471069fb0e188eeaff69b8e8db6564a8'
if ($SecurityAudit) {
    Write-Output ''
    Write-Output 'Security audit skill (Cloudflare):'
    $skillDest = Join-Path (Join-Path $ClaudeDir 'skills') 'security-audit'
    $marker = Join-Path $skillDest '.pinned-commit'
    if ((Test-Path -LiteralPath $marker) -and (Get-Content -LiteralPath $marker -Raw).Trim() -eq $AuditSkillCommit) {
        Write-Output "  same       ~/.claude/skills/security-audit at $($AuditSkillCommit.Substring(0, 7))"
    } else {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('security-audit-skill-' + [guid]::NewGuid().ToString('N'))
        try {
            git init -q $tmp
            git -C $tmp fetch -q --depth 1 $AuditSkillRepo $AuditSkillCommit
            if ($LASTEXITCODE -ne 0) { throw "git fetch of $AuditSkillRepo at $AuditSkillCommit failed with code $LASTEXITCODE" }
            git -C $tmp -c advice.detachedHead=false checkout -q FETCH_HEAD
            if ($LASTEXITCODE -ne 0) { throw "git checkout failed with code $LASTEXITCODE" }
            if (Test-Path -LiteralPath $skillDest) {
                # The backup goes outside ~/.claude/skills, or Claude Code would load it as a second skill.
                $backup = Join-Path (Join-Path $ClaudeDir 'skills-backup') "security-audit-$stamp"
                New-Item -ItemType Directory -Force -Path (Split-Path -Parent $backup) | Out-Null
                Move-Item -LiteralPath $skillDest -Destination $backup
                Write-Output "  old copy moved to $backup"
            }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $skillDest) | Out-Null
            Copy-Item -LiteralPath (Join-Path (Join-Path $tmp 'skills') 'security-audit') -Destination $skillDest -Recurse
            Set-Content -LiteralPath $marker -Value $AuditSkillCommit -NoNewline
            Write-Output "  installed  ~/.claude/skills/security-audit at $($AuditSkillCommit.Substring(0, 7))"
        } finally {
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}

Write-Output ''
Write-Output 'Done. After a git pull in the playbook, run this script again to pick up changes to home/.'
