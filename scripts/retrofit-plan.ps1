# Usage: pwsh ~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target <project folder> [-OutFile <path>] [-Force] [-Template]
#        pwsh ~/github/ai-playbook/scripts/retrofit-plan.ps1 -Target <project folder> -Stdout [-Template]
#
# Writes a retrofit plan for an existing Org A or Org B app (checklists/retrofit.md, step 3). It runs
# check-standard.ps1 -Json on the target and turns every FAIL, WARN and ACCEPTED line into one row of a Markdown table:
# priority, check id, what was found, the rule it comes from, a suggested action and an empty Decision column for the
# owner (fix / accept / later: <event>).
#
# Read-only on the target, except the plan file itself. The default plan file is <target>/.ai/decisions/retrofit-plan.md;
# an existing plan is never overwritten unless -Force is given. -Stdout prints the plan and writes no file (the playbook
# MCP server uses it). -Template runs check-standard in template mode.
# Exit code: 0 plan written or printed, 1 it could not be made, 2 the plan file already exists (use -Force).
# Runs in PowerShell 7 (pwsh) on Windows, macOS and Linux, and in Windows PowerShell 5.1. Run it from any folder.
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [string]$OutFile = '',
    [switch]$Force,
    [switch]$Stdout,
    [switch]$Template,
    # Reference folders passed to check-standard (skipped by code checks, still scanned for secrets).
    [string[]]$Reference = @()
)

# A leading ~ is the home folder on every OS (some shells pass it through unexpanded).
if ($Target -match '^~([\\/]|$)') { $Target = Join-Path $HOME ($Target.Substring(1).TrimStart([char[]]'\/').Replace('\', '/')) }
if ($OutFile -match '^~([\\/]|$)') { $OutFile = Join-Path $HOME ($OutFile.Substring(1).TrimStart([char[]]'\/').Replace('\', '/')) }
$ErrorActionPreference = 'Stop'

function Stop-Plan([string]$Message, [int]$Code = 1) {
    [Console]::Error.WriteLine("retrofit-plan: $Message")
    exit $Code
}

# ---------- what each check id maps to ----------

# Priority: 1 security and secrets, 2 student or personal data and privacy, 3 sign-in and roles, 4 servers and versions,
# 5 database conventions, 6 UI and appearance, 7 docs and profile.
$PriorityNames = @{ 1 = 'security and secrets'; 2 = 'student or personal data'; 3 = 'sign-in and roles'; 4 = 'servers and versions'
    5 = 'database conventions'; 6 = 'UI and appearance'; 7 = 'docs and profile'
}

# Each entry: priority, rule (standard file and section), suggested action. Exact ids first, then area prefixes.
$Map = @{
    'profile.exists'        = @(7, 'standards/README.md, "The decision tree"', 'Copy templates/project-profile.md to .ai/decisions/project-profile.md and answer it as the app is today')
    'profile.placeholder'   = @(7, 'standards/README.md, "The decision tree"', 'Answer the profile row as the app is today')
    'profile.org'           = @(7, 'standards/README.md, "1. Which organization owns it?"', 'Name exactly one owning organization in the profile')
    'profile.shape'         = @(7, 'standards/README.md, "2. What shape is the app?"', 'Record the real shape; if it is not the organization''s default, write an exception (accept) and link it in the Exceptions row')
    'playbook.synced'       = @(7, 'checklists/project-setup.md, "Existing project"', 'Run scripts/sync-playbook.ps1 -Target <project> on the setup branch (retrofit step 1)')
    'playbook.version'      = @(7, 'checklists/project-setup.md, "Existing project"', 'Run scripts/sync-playbook.ps1 -Target <project> (again, on a branch, if it was synced before)')
    'version.agree'         = @(4, 'standards/shape-desktop.md, "Rules" (one version number)', 'Pick one version number and set it in every place listed, at the next release')
    'version.release-notes' = @(4, 'standards/shape-desktop.md, "Build, signing, release and updates"', 'Write the release-notes section for the current version before the next build')
    'docs.tracking'         = @(7, 'standards/shape-web-desktop.md, "AI-assisted workflow"', 'Create the missing tracking docs listed')
    'docs.claude-gemini'    = @(7, 'standards/shape-web-desktop.md, "AI-assisted workflow"', 'Make Project Overview, Tech Stack and Conventions identical in CLAUDE.md and GEMINI.md')
    'docs.data-inventory'   = @(2, 'standards/server-baseline.md, "SQL Server" (retention)', 'Say in the data inventory how long each data type is kept')
    'secrets.env-tracked'   = @(1, 'standards/server-baseline.md, "Secrets"', 'Remove the .env file from Git (git rm --cached) and rotate every secret in it')
    'secrets.gitignore'     = @(1, 'standards/server-baseline.md, "Secrets"', 'Add .env, .env.* and !.env.example to .gitignore')
    'secrets.private-keys'  = @(1, 'standards/shape-desktop.md, "Build, signing, release and updates"', 'Remove the key from the repository and its history, and replace the key')
    'secrets.pem'           = @(1, 'standards/server-baseline.md, "Secrets"', 'Confirm each certificate or public key is meant to be public; remove it if not')
    'secrets.thumbprints'   = @(1, 'standards/server-baseline.md, "Secrets"', 'Replace the thumbprint with a placeholder and read the real value from an environment variable')
    'secrets.trust-cert'    = @(1, 'standards/server-baseline.md, "SQL Server"', 'Use TrustServerCertificate=no and connect by host name, or move the setting into a file marked local-dev')
    'secrets.encrypt'       = @(1, 'standards/server-baseline.md, "SQL Server"', 'Use Encrypt=yes on every database connection')
    'identity.secrets'      = @(1, 'standards/server-baseline.md, "Secrets"', 'Move the secret to a root-only file on the host and rotate it')
    'identity.config'       = @(3, 'standards/identity.md, "Org A"', 'Read the sign-in provider address from config instead of code')
    'orgb.no-own-signin'    = @(3, 'standards/identity.md, "Org B"', 'Remove the app''s own LDAP or SAML sign-in; sit behind the portal and read its session')
    'orgb.no-kanidm'        = @(3, 'standards/identity.md, "Org B"', 'Remove Kanidm; Org B apps sign in through the portal')
    'orgb.no-login-page'    = @(3, 'standards/identity.md, "Org B"', 'Remove the login page; protected apps sit behind the portal')
    'orgb.deny-cep'         = @(3, 'standards/identity.md, "Org B"', 'Deny usertype restricted_user on the server')
    'orgb.person_id'          = @(3, 'standards/identity.md, "Org B"', 'Identify people by the session person ID and check roles on the server')
    'tabler.assets'         = @(6, 'standards/ui-appearance.md, "Getting Tabler"', 'Copy the built Tabler files into the project and serve them from there')
    'tabler.version'        = @(6, 'standards/ui-appearance.md, "Getting Tabler"', 'Record the Tabler version and where the files came from in the profile, matching the files')
    'assets.no-cdn'         = @(6, 'standards/ui-appearance.md, "Getting Tabler"', 'Serve the asset from the project instead of the CDN')
    'colours.primary'       = @(6, 'standards/ui-appearance.md, "Approved primary colours"', 'Offer only the approved primary colours')
    'fonts.students'        = @(2, 'standards/org-a.md, "Org A-only rules"', 'Serve fonts from the app or our own server')
    'sql.php-procs-only'    = @(5, 'standards/server-baseline.md, "SQL Server"', 'Move each raw query into a stored procedure and call it with EXEC')
    'sql.php-prepared'      = @(1, 'stacks/php-api.md, "Database"', 'Use a prepared statement with ? or :name parameters for each query that is built from a variable')
    'sql.migrations'        = @(5, 'standards/server-baseline.md, "SQL Server"', 'Make migrations safe to run twice: IF OBJECT_ID ... IS NULL for tables, CREATE OR ALTER for procedures')
    'sql.tests'             = @(5, 'standards/server-baseline.md, "SQL Server"', 'Add a SQL test file that runs in a transaction and always rolls back')
    'sql.purge'             = @(2, 'standards/server-baseline.md, "SQL Server"', 'Add a purge procedure for each data type and a schedule (systemd timer or cron) that runs it')
    'php.version'           = @(4, 'standards/server-baseline.md, "PHP version rule"', 'Move to a PHP version that meets the rule, or accept it until a planned event (later: <event>)')
    'desktop.permissions'   = @(1, 'standards/shape-desktop.md, "Rules"', 'Write the reason for each extra Tauri permission in .ai/decisions/, or remove the permission')
    'desktop.signing'       = @(1, 'standards/shape-desktop.md, "Build, signing, release and updates"', 'Add scripts/sign-file.ps1 that signs with an RFC 3161 timestamp')
    'pinned.versions'       = @(4, 'standards/versions.json and standards/README.md, "Quarterly version review"', 'Move to the pinned version at the next planned upgrade, or accept the difference')
    'placeholders.code'     = @(7, 'standards/README.md, "Rules that apply to every project"', 'Fill in or remove the REPLACE placeholders')
    'exceptions.invalid'    = @(7, 'standards/README.md, "Exceptions" (templates/exception.md)', 'Fix the exception file''s header lines so it is valid')
    'exceptions.expired'    = @(7, 'standards/README.md, "Exceptions" (templates/exception.md)', 'Review it with the owner: set a new Review by date, or fix the checks it covered')
    'exceptions.unused'     = @(7, 'standards/README.md, "Exceptions" (templates/exception.md)', 'Take the id out of the exception (or delete the file) if it is fixed; correct it if misspelled')
}
$AreaMap = @{
    'secrets'    = @(1, 'standards/server-baseline.md, "Secrets"')
    'identity'   = @(3, 'standards/identity.md')
    'orgb'       = @(3, 'standards/identity.md, "Org B"')
    'sql'        = @(5, 'standards/server-baseline.md, "SQL Server"')
    'php'        = @(4, 'standards/server-baseline.md, "PHP version rule"')
    'tabler'     = @(6, 'standards/ui-appearance.md')
    'colours'    = @(6, 'standards/ui-appearance.md')
    'fonts'      = @(2, 'standards/org-a.md, "Org A-only rules"')
    'desktop'    = @(1, 'standards/shape-desktop.md')
    'version'    = @(4, 'standards/shape-desktop.md, "Build, signing, release and updates"')
    'pinned'     = @(4, 'standards/versions.json')
    'profile'    = @(7, 'standards/README.md, "The decision tree"')
    'docs'       = @(7, 'standards/shape-web-desktop.md, "AI-assisted workflow"')
    'exceptions' = @(7, 'standards/README.md, "Exceptions"')
}
$FallbackAction = 'Read the message and the rule; fix it, or write an exception'

# An organization playbook adds (or replaces) entries in org/retrofit.json:
#   { "checks": { "<id>": [priority, "rule", "action"] }, "areas": { "<area>": [priority, "rule"] } }
$orgRetrofit = Join-Path (Split-Path -Parent $PSScriptRoot) 'org/retrofit.json'
if ($env:PLAYBOOK_IGNORE_ORG -ne '1' -and (Test-Path -LiteralPath $orgRetrofit)) {
    $extra = [IO.File]::ReadAllText($orgRetrofit) | ConvertFrom-Json
    if ($extra.checks) { foreach ($pr in $extra.checks.PSObject.Properties) { $Map[$pr.Name] = @($pr.Value) } }
    if ($extra.areas) { foreach ($pr in $extra.areas.PSObject.Properties) { $AreaMap[$pr.Name] = @($pr.Value) } }
}

function Get-CheckInfo([string]$Id) {
    if ($Map.ContainsKey($Id)) { return [pscustomobject]@{ Priority = [int]$Map[$Id][0]; Rule = $Map[$Id][1]; Action = $Map[$Id][2] } }
    $area = $Id.Split('.')[0]
    if ($AreaMap.ContainsKey($area)) { return [pscustomobject]@{ Priority = [int]$AreaMap[$area][0]; Rule = $AreaMap[$area][1]; Action = $FallbackAction } }
    return [pscustomobject]@{ Priority = 7; Rule = 'see standards/README.md'; Action = $FallbackAction }
}

function Format-Cell([string]$Text, [int]$Max = 300) {
    if ($null -eq $Text) { return '' }
    $t = ($Text -replace '\s+', ' ').Trim()
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max - 3).TrimEnd() + '...' }
    # Pipes would split the table cell; < and > would be read as HTML (and hide text such as <project>).
    return (($t -replace '\|', '\|') -replace '<', '&lt;' -replace '>', '&gt;')
}

# ---------- target and output ----------

if ($Stdout -and $OutFile) { Stop-Plan '-Stdout prints the plan and writes no file, so it cannot be used with -OutFile.' }
if (-not (Test-Path -LiteralPath $Target -PathType Container)) { Stop-Plan "project folder not found: $Target" }
$resolved = Resolve-Path -LiteralPath $Target
if ($resolved.Provider.Name -ne 'FileSystem') { Stop-Plan "the project folder must be a folder on disk: $Target" }
$TargetFull = $resolved.ProviderPath
# Drop a trailing separator, but keep a root (/ or C:\) whole.
if ($TargetFull.Length -gt [IO.Path]::GetPathRoot($TargetFull).Length) { $TargetFull = $TargetFull.TrimEnd([char[]]'\/') }

$PlanPath = $null
if (-not $Stdout) {
    if ($OutFile) {
        if (-not $OutFile.Trim()) { Stop-Plan '-OutFile is empty.' }
        $PlanPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutFile)
    } else {
        $PlanPath = Join-Path $TargetFull '.ai/decisions/retrofit-plan.md'
        # The default plan goes inside the project: refuse if a folder on the way (or the file) is a link to elsewhere.
        foreach ($p in @((Join-Path $TargetFull '.ai'), (Join-Path $TargetFull '.ai/decisions'), $PlanPath)) {
            # Get-Item, not Test-Path: Test-Path says a broken (dangling) link does not exist, but writing would follow it.
            $it = Get-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
            if ($it -and ($it.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                Stop-Plan "$p is a link (junction or symbolic link), so the plan is not written there. Use -OutFile or -Stdout."
            }
        }
    }
    if ((Test-Path -LiteralPath $PlanPath -PathType Container)) { Stop-Plan "the plan path is a folder: $PlanPath" }
    if ((Test-Path -LiteralPath $PlanPath) -and -not $Force) {
        Stop-Plan "a plan already exists at $PlanPath (it may hold the owner's decisions). Use -Force to replace it, or -OutFile for another file." 2
    }
}

# ---------- run check-standard ----------

$CheckScript = Join-Path $PSScriptRoot 'check-standard.ps1'
if (-not (Test-Path -LiteralPath $CheckScript -PathType Leaf)) { Stop-Plan "check-standard.ps1 is missing next to this script ($CheckScript)." }
$checkArgs = @{ Target = $TargetFull; Json = $true }
if ($Template) { $checkArgs.Template = $true }
$refList = @($Reference | ForEach-Object { $_ -split '[,;]' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
if ($refList.Count -gt 0) { $checkArgs.Reference = $refList }
$raw = ''
$ErrorActionPreference = 'Continue'
try { $raw = (& $CheckScript @checkArgs) -join "`n" }
catch { Stop-Plan "check-standard stopped with an error: $($_.Exception.Message)" }
finally { $ErrorActionPreference = 'Stop' }
$report = $null
try { $report = $raw | ConvertFrom-Json } catch { $report = $null }
if ($null -eq $report -or $report -isnot [pscustomobject] -or $report.tool -ne 'check-standard') { Stop-Plan "check-standard did not return a report. Run it by hand: scripts/check-standard.ps1 -Target $TargetFull" }

# ---------- build the plan ----------

$ProjectName = Split-Path -Leaf $TargetFull
$profilePath = Join-Path $TargetFull '.ai/decisions/project-profile.md'
if (Test-Path -LiteralPath $profilePath -PathType Leaf) {
    foreach ($line in [IO.File]::ReadAllLines($profilePath)) {
        $m = [regex]::Match($line, '^\s*\|\s*Project name\s*\|\s*([^|]*?)\s*\|')
        if ($m.Success -and $m.Groups[1].Value -and $m.Groups[1].Value -notmatch 'REPLACE') { $ProjectName = $m.Groups[1].Value; break }
    }
}

$StatusOrder = @{ FAIL = 0; WARN = 1; ACCEPTED = 2 }
$rows = New-Object System.Collections.ArrayList
$seq = 0
foreach ($c in @($report.checks)) {
    if ($null -eq $c -or -not $StatusOrder.ContainsKey([string]$c.status)) { continue }
    $info = Get-CheckInfo ([string]$c.id)
    $found = [string]$c.message
    if ($c.file) { $found += " [$($c.file)]" }
    $action = $info.Action
    if ($c.id -eq 'secrets.env-tracked' -and $found -match 'Not a git repository') {
        $action = 'Put the project under Git (checklists/project-setup.md), then re-run check-standard'
    }
    $decision = ''
    if ($c.status -eq 'ACCEPTED') {
        $excName = [IO.Path]::GetFileName([string]$c.exception)
        if ($c.kind -eq 'later') {
            $decision = "later: $($c.until) ($excName)"
            $action = "Already accepted until $($c.until) (review by $($c.reviewBy)): fix it at that event"
        } else {
            $decision = "accept ($excName)"
            $action = "Already accepted (review by $($c.reviewBy)): look again at the review date"
        }
        $found = "(was $($c.originalStatus)) $found"
    }
    $seq++
    [void]$rows.Add([pscustomobject]@{
            Priority = $info.Priority; Order = $StatusOrder[[string]$c.status]; Seq = $seq; Status = [string]$c.status; Id = [string]$c.id
            Found = $found; Rule = $info.Rule; Action = $action; Decision = $decision
        })
}
$rows = @($rows | Sort-Object Priority, Order, Id, Seq)

$counts = $report.counts
$accepted = if ($null -ne $counts.ACCEPTED) { $counts.ACCEPTED } else { 0 }
$today = Get-Date -Format 'yyyy-MM-dd'
$mode = if ($report.template) { 'template' } else { 'release' }
$sb = New-Object System.Text.StringBuilder
function Add-Line([string]$Text = '') { [void]$sb.Append($Text).Append("`n") }

Add-Line "# Retrofit plan: $ProjectName"
Add-Line
Add-Line "Made $today by ``scripts/retrofit-plan.ps1`` (playbook $($report.playbookVersion)), from a check-standard run in $mode mode."
Add-Line "check-standard result: **$($report.result)** ($($counts.PASS) pass, $($counts.WARN) warn, $($counts.FAIL) fail, $($counts.SKIP) skip, $accepted accepted)."
Add-Line
Add-Line 'How to use it (`checklists/retrofit.md`): the owner fills in the **Decision** column for every FAIL and WARN row with'
Add-Line '`fix`, `accept` or `later: <event>`. The owner approves every `accept` and `later` before it is relied on. ACCEPTED rows'
Add-Line 'already have an exception file. Priority: 1 security and secrets, 2 student or personal data, 3 sign-in and roles,'
Add-Line '4 servers and versions, 5 database conventions, 6 UI and appearance, 7 docs and profile.'
Add-Line
if ($rows.Count -eq 0) {
    Add-Line 'Nothing to decide: check-standard found no FAIL, WARN or ACCEPTED lines. The project already meets the standard.'
} else {
    Add-Line '| # | Priority | Status | Check | What was found | Rule | Suggested action | Decision |'
    Add-Line '|---|---|---|---|---|---|---|---|'
    $n = 0
    foreach ($r in $rows) {
        $n++
        Add-Line ('| {0} | {1} ({2}) | {3} | `{4}` | {5} | {6} | {7} | {8} |' -f $n, $r.Priority, $PriorityNames[$r.Priority], $r.Status, (Format-Cell ($r.Id -replace '`', '') 100),
            (Format-Cell $r.Found), (Format-Cell $r.Rule 200), (Format-Cell $r.Action 200), (Format-Cell $r.Decision 200))
    }
}
Add-Line
Add-Line '## Next steps'
Add-Line
Add-Line '1. For each `accept` or `later: <event>` row, write an exception file from `templates/exception.md` at'
Add-Line '   `.ai/decisions/exception-<short-name>.md`, with the row''s check id on its Check line, and get the owner''s approval and a'
Add-Line '   review date. Rules with a planned event (a cloud move, a server rebuild) are good `later` candidates.'
Add-Line '2. Turn the `fix` rows into tasks in `.ai/tasks/` (template `templates/TASK.md`), highest priority first, one task per'
Add-Line '   fix, each on its own branch with tests.'
Add-Line '3. After each task, re-run check-standard from any folder:'
Add-Line "   ``pwsh ~/github/ai-playbook/scripts/check-standard.ps1 -Target '$TargetFull'``."
Add-Line '   The retrofit is done when there is no FAIL and every remaining item is ACCEPTED with a review date.'
Add-Line '4. Retrofit never forces a rewrite: changing the app''s shape or framework is a project decision, not a plan row.'

$md = $sb.ToString()

if ($Stdout) {
    # Run as a child process with stdout piped (the MCP server), print UTF-8. In a console, or captured in-process with
    # $x = & retrofit-plan.ps1 -Stdout, leave the console's encoding alone.
    try { if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } } catch { }
    Write-Output $md
    exit 0
}

try {
    $dir = Split-Path -Parent $PlanPath
    if ($dir -and -not (Test-Path -LiteralPath $dir -PathType Container)) { [void][IO.Directory]::CreateDirectory($dir) }
    $bytes = (New-Object Text.UTF8Encoding $false).GetBytes($md)
    # Without -Force, CreateNew fails if a plan appeared while check-standard ran, so it is never overwritten.
    $fileMode = if ($Force) { [IO.FileMode]::Create } else { [IO.FileMode]::CreateNew }
    $fs = [IO.File]::Open($PlanPath, $fileMode, [IO.FileAccess]::Write, [IO.FileShare]::None)
    try { $fs.Write($bytes, 0, $bytes.Length) } finally { $fs.Dispose() }
} catch {
    if (-not $Force -and (Test-Path -LiteralPath $PlanPath -PathType Leaf)) {
        Stop-Plan "a plan already exists at $PlanPath (it may hold the owner's decisions). Use -Force to replace it, or -OutFile for another file." 2
    }
    Stop-Plan "could not write the plan to ${PlanPath}: $($_.Exception.Message)"
}
Write-Output ("Retrofit plan written: {0} ({1} rows: {2} fail, {3} warn, {4} accepted)" -f $PlanPath, $rows.Count, $counts.FAIL, $counts.WARN, $accepted)
exit 0
