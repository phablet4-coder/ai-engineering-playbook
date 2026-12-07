# Usage: pwsh ~/github/ai-playbook/scripts/check-standard.ps1 -Target <project folder> [-Template] [-Json]
#
# Checks an Org A or Org B project against standards/*.md before a release. Read-only: it never changes a file.
# One line per check: PASS / WARN / FAIL / SKIP, a plain-language reason and the file to look at.
# A FAIL or WARN whose check id is listed in a valid exception file (.ai/decisions/exception-*.md, template
# templates/exception.md) shows as ACCEPTED, with the file that accepts it; ACCEPTED never fails the run.
# Exit code 0 only when nothing FAILs. -Template turns the project profile's REPLACE rows into warnings (for the
# template repositories). -Json prints one JSON object instead (for the playbook MCP server and retrofit-plan.ps1).
# Pinned versions and fixed lists come from standards/versions.json (updated at the quarterly review).
# In an organization playbook (one with org/org.json) the profile must name that organization, its standards and
# versions.json come from org/standards/, and org/checks.ps1 adds its own checks. See org/README.md.
# How to add a check: scripts/README-check-standard.md.
# Runs in PowerShell 7 (pwsh) on Windows, macOS and Linux, and in Windows PowerShell 5.1. Run it from any folder.
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [switch]$Template,
    [switch]$Json,
    # Reference folders (relative to the target), on top of .ai/reference-paths.txt. Comma-separated also works.
    [string[]]$Reference = @()
)

# A leading ~ is the home folder on every OS (some shells pass it through unexpanded).
if ($Target -match '^~([\\/]|$)') { $Target = Join-Path $HOME ($Target.Substring(1).TrimStart([char[]]'\/').Replace('\', '/')) }
$ErrorActionPreference = 'Continue'
$Playbook = Split-Path -Parent $PSScriptRoot
$script:Results = New-Object System.Collections.ArrayList
$script:Exceptions = New-Object System.Collections.ArrayList
$PlaceholderStatus = if ($Template) { 'WARN' } else { 'FAIL' }
# An organization playbook: one organization, described in org/org.json (org/README.md).
$OrgDir = Join-Path $Playbook 'org'
$OrgDef = $null
$orgJson = Join-Path $OrgDir 'org.json'
# PLAYBOOK_IGNORE_ORG=1 (the test suites) checks as the base playbook would, with the example organizations.
if ($env:PLAYBOOK_IGNORE_ORG -ne '1' -and (Test-Path -LiteralPath $orgJson)) { $OrgDef = [IO.File]::ReadAllText($orgJson) | ConvertFrom-Json }
# The organization's database: sqlserver (the default: stored procedures only) or postgresql (prepared statements).
$Postgres = [bool]($OrgDef -and "$($OrgDef.database)" -eq 'postgresql')

function Add-Check {
    param([string]$Id, [string]$Status, [string]$Message, [string]$File = '')
    [void]$script:Results.Add([pscustomobject]@{ id = $Id; status = $Status; message = $Message; file = $File })
}

function Write-Report {
    param([int]$Code)
    $counts = [ordered]@{ PASS = 0; WARN = 0; FAIL = 0; SKIP = 0; ACCEPTED = 0 }
    foreach ($r in $script:Results) { $counts[$r.status]++ }
    $overall = if ($counts.FAIL -gt 0) { 'FAIL' } elseif ($counts.WARN -gt 0) { 'PASS with warnings' } else { 'PASS' }
    if ($Json) {
        # Read by another process (the MCP server decodes UTF-8): print UTF-8, not the console code page.
        try { if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } } catch { }
        [pscustomobject]@{
            tool            = 'check-standard'
            target          = $TargetFull
            template        = [bool]$Template
            playbookVersion = $script:PlaybookVersion
            versionsFile    = $script:VersionsPath
            result          = $overall
            counts          = [pscustomobject]$counts
            checks          = @($script:Results)
            exceptions      = @($script:Exceptions)
        } | ConvertTo-Json -Depth 6
    } else {
        Write-Output ("check-standard: {0}" -f $TargetFull)
        $mode = if ($Template) { 'template (profile placeholders are warnings)' } else { 'release' }
        Write-Output ("Mode: {0}. Playbook {1}. Versions file reviewed {2}." -f $mode, $script:PlaybookVersion, $script:VersionsReviewed)
        Write-Output ''
        $w = if ($counts.ACCEPTED -gt 0) { 8 } else { 4 }
        foreach ($r in $script:Results) {
            $line = ('{0,-' + $w + '}  {1,-26} {2}') -f $r.status, $r.id, $r.message
            if ($r.file) { $line += "  [$($r.file)]" }
            if ($r.status -eq 'ACCEPTED') {
                $how = if ($r.kind -eq 'later') { "later, until $($r.until)" } else { 'accepted' }
                $line += "  (was $($r.originalStatus); $how; exception $($r.exception), review by $($r.reviewBy))"
            }
            Write-Output $line
        }
        Write-Output ''
        Write-Output ("Result: {0} ({1} pass, {2} warn, {3} fail, {4} skip, {5} accepted)" -f $overall, $counts.PASS, $counts.WARN, $counts.FAIL, $counts.SKIP, $counts.ACCEPTED)
    }
    exit $Code
}

# ---------- helpers ----------

function Invoke-GitLines {
    param([string]$Dir, [string[]]$GitArgs)
    $old = $ErrorActionPreference
    $ErrorActionPreference = 'SilentlyContinue'
    $out = $null
    # git prints UTF-8 (core.quotepath=off); decode it as UTF-8, not the Windows console code page.
    $oldEnc = $null
    try { $oldEnc = [Console]::OutputEncoding; [Console]::OutputEncoding = New-Object Text.UTF8Encoding $false } catch { $oldEnc = $null }
    try { $out = & git -C $Dir -c core.quotepath=off @GitArgs 2>$null; $script:GitExit = $LASTEXITCODE }
    catch { $script:GitExit = 1 }
    finally {
        $ErrorActionPreference = $old
        if ($null -ne $oldEnc) { try { [Console]::OutputEncoding = $oldEnc } catch { } }
    }
    if ($null -eq $out) { return @() }
    return @($out | Where-Object { $_ -ne $null -and $_ -ne '' })
}

$script:TextCache = @{}
$BinaryExt = @('.png', '.jpg', '.jpeg', '.gif', '.ico', '.icns', '.bmp', '.webp', '.woff', '.woff2', '.ttf', '.otf', '.eot',
    '.pdf', '.zip', '.gz', '.7z', '.exe', '.msi', '.dll', '.pdb', '.lib', '.so', '.dylib', '.pfx', '.p12', '.cer', '.der',
    '.intunewin', '.docx', '.xlsx', '.pptx', '.mp4', '.mp3', '.wav', '.bin', '.db', '.mdf', '.ldf', '.bak')

function Get-Ext([string]$Rel) { return [IO.Path]::GetExtension($Rel).ToLower() }
function Get-Name([string]$Rel) { return [IO.Path]::GetFileName($Rel) }

function Get-Text([string]$Rel) {
    if ($script:TextCache.ContainsKey($Rel)) { return $script:TextCache[$Rel] }
    $text = $null
    $full = Join-Path $TargetFull $Rel
    if (($BinaryExt -notcontains (Get-Ext $Rel)) -and (Test-Path -LiteralPath $full -PathType Leaf)) {
        $len = (Get-Item -LiteralPath $full -Force).Length
        if ($len -le 2MB) {
            try { $text = [IO.File]::ReadAllText($full) } catch { $text = $null }
            if ($null -ne $text -and $text.IndexOf([char]0) -ge 0) {
                # Many NULs = binary. A stray one (a "\0" typed into a doc) should not hide the file from the checks.
                $nul = $text.Length - $text.Replace([string][char]0, '').Length
                if ($nul -gt [Math]::Max(2, $text.Length / 1000)) { $text = $null } else { $text = $text.Replace([string][char]0, ' ') }
            }
        }
    }
    $script:TextCache[$Rel] = $text
    return $text
}

function Get-Lines([string]$Rel) {
    $t = Get-Text $Rel
    if ($null -eq $t) { return @() }
    return $t -split "`r?`n"
}

function Format-FileList([string[]]$List, [int]$Max = 4) {
    $u = @($List | Select-Object -Unique)
    $shown = ($u | Select-Object -First $Max) -join ', '
    if ($u.Count -gt $Max) { $shown += " (+$($u.Count - $Max) more)" }
    return $shown
}

# Finds regex hits in a set of files. Returns objects with File, Line (number) and Text.
function Find-InFiles {
    param([string[]]$FileList, [string]$Pattern, [switch]$CaseSensitive, [switch]$SkipCommentLines)
    $opts = if ($CaseSensitive) { [Text.RegularExpressions.RegexOptions]::None } else { [Text.RegularExpressions.RegexOptions]::IgnoreCase }
    $rx = New-Object Text.RegularExpressions.Regex($Pattern, $opts)
    $hits = New-Object System.Collections.ArrayList
    foreach ($f in $FileList) {
        $lines = Get-Lines $f
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $l = $lines[$i]
            if ($SkipCommentLines -and $l -match '^\s*(//|/\*|\*|#|<!--|;|--)') { continue }
            if ($rx.IsMatch($l)) { [void]$hits.Add([pscustomobject]@{ File = $f; Line = $i + 1; Text = $l.Trim() }) }
        }
    }
    return $hits.ToArray()
}

function Format-Hits($Hits, [int]$Max = 3) {
    $parts = @($Hits | Select-Object -First $Max | ForEach-Object { "$($_.File):$($_.Line)" })
    $s = $parts -join ', '
    if ($Hits.Count -gt $Max) { $s += " (+$($Hits.Count - $Max) more)" }
    return $s
}

function Read-ProfileTable([string]$Path) {
    $rows = [ordered]@{}
    foreach ($line in [IO.File]::ReadAllLines($Path)) {
        $t = $line.Trim()
        if (-not $t.StartsWith('|') -or $t -match '^\|\s*:?-') { continue }
        $cells = @($t.Trim('|').Split('|') | ForEach-Object { $_.Trim() })
        if ($cells.Count -lt 2 -or $cells[0] -eq 'Question' -or $cells[0] -eq '') { continue }
        $notes = if ($cells.Count -gt 2) { ($cells[2..($cells.Count - 1)] -join ' | ') } else { '' }
        $rows[$cells[0].ToLower()] = [pscustomobject]@{ Question = $cells[0]; Answer = $cells[1]; Notes = $notes }
    }
    return $rows
}

function Get-Row($Rows, [string]$Key) {
    if ($null -eq $Rows) { return $null }
    if ($Rows.Contains($Key)) { return $Rows[$Key] }
    foreach ($k in $Rows.Keys) { if ($k.StartsWith($Key)) { return $Rows[$k] } }
    return $null
}

function Get-Answer($Rows, [string]$Key) {
    $r = Get-Row $Rows $Key
    if ($null -eq $r) { return '' }
    return $r.Answer
}

function Test-PhpRule([int]$Major, [int]$Minor) {
    # Returns @(status, reason)
    $min = [version]$V.php.minimum
    $new = [version]$V.php.newestRelease
    $maxBehind = [int]$V.php.maxMinorsBehindNewest
    $have = New-Object Version($Major, $Minor)
    if ($have -lt $min) { return @('FAIL', "PHP $Major.$Minor is below the $($V.php.minimum) minimum") }
    if ($have -gt $new) { return @('WARN', "PHP $Major.$Minor is newer than the newest release in versions.json ($($V.php.newestRelease)): update versions.json") }
    if ($Major -ne $new.Major) { return @('WARN', "PHP $Major.$Minor vs newest $($V.php.newestRelease): different major versions, check the two-versions rule by hand") }
    if (($new.Minor - $Minor) -gt $maxBehind) { return @('FAIL', "PHP $Major.$Minor is more than $maxBehind minor versions behind the newest release ($($V.php.newestRelease))") }
    return @('PASS', "PHP $Major.$Minor")
}

# ---------- target, playbook, versions.json ----------

if (-not (Test-Path -LiteralPath $Target -PathType Container)) {
    $TargetFull = $Target
    $script:PlaybookVersion = 'unknown'; $script:VersionsReviewed = 'unknown'
    Add-Check 'target' 'FAIL' 'Project folder not found' $Target
    Write-Report 1
}
$TargetFull = (Resolve-Path -LiteralPath $Target).ProviderPath
# Drop a trailing separator, but keep a root (/ or C:\) whole.
if ($TargetFull.Length -gt [IO.Path]::GetPathRoot($TargetFull).Length) { $TargetFull = $TargetFull.TrimEnd([char[]]'\/') }

$script:PlaybookVersion = 'unknown'
$pv = @(Invoke-GitLines $Playbook @('describe', '--tags', '--always'))
if ($script:GitExit -eq 0 -and $pv.Count -gt 0) { $script:PlaybookVersion = $pv[0] }

$script:VersionsPath = if ($OrgDef) { Join-Path $OrgDir 'standards/versions.json' } else { '' }
if (-not $script:VersionsPath -or -not (Test-Path -LiteralPath $script:VersionsPath)) { $script:VersionsPath = Join-Path $Playbook 'standards/versions.json' }
if (-not (Test-Path -LiteralPath $script:VersionsPath)) { $script:VersionsPath = Join-Path $TargetFull '.ai/standards/versions.json' }
if (-not (Test-Path -LiteralPath $script:VersionsPath)) {
    $script:VersionsReviewed = 'missing'
    Add-Check 'versions-file' 'FAIL' 'standards/versions.json not found in the playbook or the project (.ai/standards)' 'standards/versions.json'
    Write-Report 1
}
$V = [IO.File]::ReadAllText($script:VersionsPath) | ConvertFrom-Json
$script:VersionsReviewed = $V.reviewed

# ---------- file inventory ----------

$ExcludeDirs = @('node_modules', 'vendor', 'target', 'dist', '.git', 'bower_components', 'backups', '.vs', '.idea', '.vscode')
function Test-ExcludedPath([string]$Rel) {
    foreach ($seg in $Rel.Split('/')) { if ($ExcludeDirs -contains $seg) { return $true } }
    if ($Rel -match '(^|/)gen/schemas/') { return $true }
    return $false
}

$IsGit = $false
$Tracked = @()
$top = @(Invoke-GitLines $TargetFull @('rev-parse', '--show-toplevel'))
if ($script:GitExit -eq 0 -and $top.Count -gt 0) {
    $IsGit = $true
    $Tracked = @(Invoke-GitLines $TargetFull @('ls-files') | Where-Object { Test-Path -LiteralPath (Join-Path $TargetFull $_) -PathType Leaf })
    $AllFiles = @(Invoke-GitLines $TargetFull @('ls-files', '-co', '--exclude-standard') | Select-Object -Unique |
        Where-Object { (Test-Path -LiteralPath (Join-Path $TargetFull $_) -PathType Leaf) -and -not (Test-ExcludedPath $_) })
} else {
    $list = New-Object System.Collections.ArrayList
    $stack = New-Object System.Collections.Stack
    $stack.Push($TargetFull)
    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($item in (Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue)) {
            if ($item.PSIsContainer) {
                # Links to folders are not followed: a link cycle would never end.
                if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }
                if ($ExcludeDirs -notcontains $item.Name) { $stack.Push($item.FullName) }
            } else {
                $rel = $item.FullName.Substring($TargetFull.Length + 1) -replace '\\', '/'
                if (-not (Test-ExcludedPath $rel)) { [void]$list.Add($rel) }
            }
        }
    }
    $AllFiles = @($list | Sort-Object)
}

# Project files: everything except the synced playbook copy in .ai/ (which quotes the rules it describes).
$ProjFiles = @($AllFiles | Where-Object { -not $_.StartsWith('.ai/') })

$LockNames = @('Cargo.lock', 'package-lock.json', 'yarn.lock', 'pnpm-lock.yaml', 'composer.lock')

# Reference folders: material kept for reference, not live code (a database schema export, a vendor's sample, an old
# copy kept for comparison). Code checks skip them; secret scans still read them. Listed in .ai/reference-paths.txt
# (one folder per line, # starts a comment) and/or passed with -Reference, which needs no change to the project.
$RefDirs = New-Object System.Collections.ArrayList
$RefProblems = New-Object System.Collections.ArrayList
$refEntries = New-Object System.Collections.ArrayList
$refFile = Join-Path (Join-Path $TargetFull '.ai') 'reference-paths.txt'
if (Test-Path -LiteralPath $refFile -PathType Leaf) {
    foreach ($l in (Get-Content -LiteralPath $refFile -ErrorAction SilentlyContinue)) { [void]$refEntries.Add(($l -replace '#.*$', '')) }
}
foreach ($r in $Reference) { foreach ($part in ($r -split '[,;]')) { [void]$refEntries.Add($part) } }
foreach ($entry in $refEntries) {
    $raw = $entry.Trim().Replace('\', '/')
    $e = $raw.Trim('/')
    if ($e.StartsWith('./')) { $e = $e.Substring(2) }
    if (-not $e) { continue }
    if ($raw.StartsWith('/') -or $e -eq '.' -or $e -match '(^|/)\.\.(/|$)' -or $e -match '^[A-Za-z]:' -or $e -match '[*?]') {
        [void]$RefProblems.Add("'$($entry.Trim())' is not a folder inside the project (use a relative path, no .., no wildcards)"); continue
    }
    if (-not (Test-Path -LiteralPath (Join-Path $TargetFull $e) -PathType Container)) {
        [void]$RefProblems.Add("'$e' does not exist"); continue
    }
    if (-not ($RefDirs -contains $e)) { [void]$RefDirs.Add($e) }
}
# Linux file names are case-sensitive; Windows and (by default) macOS are not.
$RefCompare = if ($IsLinux) { [StringComparison]::Ordinal } else { [StringComparison]::OrdinalIgnoreCase }
function Test-ReferencePath([string]$Rel) {
    foreach ($d in $RefDirs) { if ($Rel.StartsWith($d + '/', $RefCompare)) { return $true } }
    return $false
}
$RefFiles = @($ProjFiles | Where-Object { Test-ReferencePath $_ })
# Secret scans read every project file, reference folders included, except lock files.
$SecretScanFiles = @($ProjFiles | Where-Object { $LockNames -notcontains (Get-Name $_) })
if ($RefDirs.Count -gt 0) { $ProjFiles = @($ProjFiles | Where-Object { -not (Test-ReferencePath $_) }) }
$CodeExt = @('.php', '.phtml', '.html', '.htm', '.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs', '.css', '.scss', '.less', '.vue',
    '.svelte', '.json', '.sql', '.ini', '.conf', '.cfg', '.yaml', '.yml', '.toml', '.rs', '.ps1', '.psm1', '.sh', '.xml',
    '.env', '.example', '.service', '.timer', '.py', '.txt')
function Test-Minified([string]$Rel) { return ((Get-Name $Rel) -match '\.min\.(js|css)$') }
# Code and config files, minus vendored minified files, lock files and docs.
$CodeFiles = @($ProjFiles | Where-Object {
        $n = Get-Name $_
        (($CodeExt -contains (Get-Ext $_)) -or $n -like 'Dockerfile*' -or $n -like 'Containerfile*') -and
        ($LockNames -notcontains $n) -and -not (Test-Minified $_) -and ((Get-Ext $_) -ne '.txt')
    })
$ServedExt = @('.html', '.htm', '.php', '.phtml', '.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs', '.css', '.scss', '.less', '.vue', '.svelte')
$ServedFiles = @($CodeFiles | Where-Object { $ServedExt -contains (Get-Ext $_) })
$PhpFiles = @($ProjFiles | Where-Object { @('.php', '.phtml') -contains (Get-Ext $_) })
$SqlFiles = @($ProjFiles | Where-Object { (Get-Ext $_) -eq '.sql' })
if ($RefDirs.Count -gt 0) {
    Add-Check 'reference.paths' 'PASS' "$($RefFiles.Count) files in reference folders are skipped by code checks, still scanned for secrets: $(Format-FileList @($RefDirs))"
}
foreach ($p in $RefProblems) { Add-Check 'reference.paths' 'WARN' "Reference folder ignored: $p" '.ai/reference-paths.txt' }

# ---------- 1. project profile ----------

$ProfileRel = '.ai/decisions/project-profile.md'
$ProfilePath = Join-Path $TargetFull '.ai/decisions/project-profile.md'
$P = $null
$Org = $null          # 'orga' | 'orgb' | 'personal'
$Shape = $null        # 'desktop' | 'web' | 'webdesktop'
$Students = $true     # strict default when unknown
$Protected = $true    # strict default when unknown
$TablerKit = $false
$KitName = 'not recorded'
$ProfileOk = $false

if (-not (Test-Path -LiteralPath $ProfilePath)) {
    Add-Check 'profile.exists' 'FAIL' 'No project profile: copy templates/project-profile.md to .ai/decisions/ and answer it (standards/README.md)' $ProfileRel
} else {
    $P = Read-ProfileTable $ProfilePath
    if ($P.Count -lt 5) {
        Add-Check 'profile.exists' 'FAIL' 'Project profile has no question table (expected | Question | Answer | Notes |)' $ProfileRel
        $P = $null
    } else {
        Add-Check 'profile.exists' 'PASS' "Project profile found ($($P.Count) rows)" $ProfileRel
        $ProfileOk = $true
    }
}

if ($P) {
    # Placeholders: REPLACE, YYYY-MM-DD, the template's own option list ("a / b"), or an empty required answer. A single
    # answer in the template is a default that an organization playbook filled in, so a profile may keep it.
    $TplPath = if ($OrgDef) { Join-Path $OrgDir 'templates/project-profile.md' } else { '' }
    if (-not $TplPath -or -not (Test-Path -LiteralPath $TplPath)) { $TplPath = Join-Path $Playbook 'templates/project-profile.md' }
    $Tpl = if (Test-Path -LiteralPath $TplPath) { Read-ProfileTable $TplPath } else { $null }
    $Required = @('project name', 'what it does (one sentence)', 'owning organization', 'app shape', 'who uses it', 'protected or public', 'profile written')
    $placeholderRows = 0
    foreach ($k in $P.Keys) {
        $row = $P[$k]
        $a = $row.Answer
        $why = $null
        if ($a -cmatch 'REPLACE') { $why = 'still says REPLACE' }
        elseif ($a -match 'YYYY-MM-DD') { $why = 'date not filled in' }
        elseif ($a -eq '' -and $Required -contains $k) { $why = 'no answer' }
        elseif ($Tpl -and $Tpl.Contains($k) -and $Tpl[$k].Answer -match ' / ' -and $a -eq $Tpl[$k].Answer) { $why = 'still the template''s list of options' }
        if ($why) {
            $placeholderRows++
            Add-Check 'profile.placeholder' $PlaceholderStatus "Profile row '$($row.Question)' $why" $ProfileRel
        }
    }
    if ($placeholderRows -eq 0) { Add-Check 'profile.placeholder' 'PASS' 'No placeholder rows in the profile' $ProfileRel }

    # Organization
    $orgAns = Get-Answer $P 'owning organization'
    if ($OrgDef) {
        $orgRe = if ($OrgDef.profileMatch) { $OrgDef.profileMatch } else { '\b' + [regex]::Escape($OrgDef.name) + '\b' }
        if ($orgAns -match "(?i)$orgRe") { $Org = $OrgDef.id; Add-Check 'profile.org' 'PASS' "Owning organization: $($OrgDef.name)" $ProfileRel }
        else { Add-Check 'profile.org' 'FAIL' "This is the $($OrgDef.name) playbook: the owning organization must be $($OrgDef.name) (found '$orgAns')" $ProfileRel }
    } else {
    $isI = $orgAns -match '\borg\s*-?\s*a\b'
    $isK = $orgAns -match '\borg\s*-?\s*b\b'
    $isP = $orgAns -match '\bpersonal\b'
    if ($isP -and -not $isI -and -not $isK) { $Org = 'personal'; Add-Check 'profile.org' 'PASS' 'Owner: Personal (general checks only; the organization-specific checks are skipped)' $ProfileRel }
    elseif ($isI -and -not $isK) { $Org = 'orga'; Add-Check 'profile.org' 'PASS' 'Owning organization: Org A' $ProfileRel }
    elseif ($isK -and -not $isI) { $Org = 'orgb'; Add-Check 'profile.org' 'PASS' 'Owning organization: Org B' $ProfileRel }
    else { Add-Check 'profile.org' 'FAIL' "Owning organization must be exactly one of Org A, Org B or Personal (found '$orgAns')" $ProfileRel }
    }

    # Shape
    $shapeAns = (Get-Answer $P 'app shape').ToLower()
    if ($shapeAns -match 'desktop\s*/\s*web|web\s*/\s*desktop|web\s*/\s*web') {
        Add-Check 'profile.shape' 'FAIL' "App shape must be one of Desktop, Web, Web and desktop (found '$shapeAns')" $ProfileRel
    } elseif ($shapeAns -match '(web\s*(and|&|\+)\s*desktop|desktop\s*(and|&|\+)\s*web)') { $Shape = 'webdesktop' }
    elseif ($shapeAns -match 'desktop') { $Shape = 'desktop' }
    elseif ($shapeAns -match '\bweb\b') { $Shape = 'web' }
    else { Add-Check 'profile.shape' 'FAIL' "App shape must be one of Desktop, Web, Web and desktop (found '$shapeAns')" $ProfileRel }

    if ($Shape) {
        $shapeName = @{ desktop = 'Desktop'; web = 'Web'; webdesktop = 'Web and desktop' }[$Shape]
        $orgName = if ($Org -eq 'orgb') { 'Org B' } elseif ($Org -eq 'orga') { 'Org A' } else { 'its organization' }
        $allowed = @()
        if ($OrgDef -and $Org -eq $OrgDef.id) { $orgName = $OrgDef.name; $allowed = @($OrgDef.shapes) }
        if ($Org -eq 'orga') { $allowed = @('desktop', 'webdesktop') }
        if ($Org -eq 'orgb') { $allowed = @('web') }
        if ($Org -and $Org -ne 'personal' -and $allowed -notcontains $Shape) {
            # Non-default shape: needs a linked exception decision that exists.
            $linkText = (Get-Row $P 'app shape').Answer + ' ' + (Get-Row $P 'app shape').Notes + ' ' + (Get-Answer $P 'exceptions') + ' ' + ((Get-Row $P 'exceptions').Notes)
            $links = @([regex]::Matches($linkText, '`([^`]+\.md)`|\]\(([^)]+\.md)\)') | ForEach-Object { if ($_.Groups[1].Success) { $_.Groups[1].Value } else { $_.Groups[2].Value } })
            $found = @()
            $missing = @()
            foreach ($l in $links) {
                $cands = @((Join-Path $TargetFull $l), (Join-Path (Join-Path $TargetFull '.ai/decisions') $l))
                if ($cands | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf }) { $found += $l } else { $missing += $l }
            }
            $decisionLinks = @($found | Where-Object { $_ -notmatch '^(\.ai/)?standards/' })
            if ($decisionLinks.Count -gt 0) {
                Add-Check 'profile.shape' 'PASS' "App shape: $shapeName (non-default for $orgName; exception: $(Format-FileList $decisionLinks))" $ProfileRel
            } elseif ($missing.Count -gt 0) {
                Add-Check 'profile.shape' 'FAIL' "App shape $shapeName is non-default for $orgName and the linked exception file does not exist: $(Format-FileList $missing)" $ProfileRel
            } else {
                Add-Check 'profile.shape' 'FAIL' "App shape $shapeName is non-default for ${orgName}: link the approved exception decision (.ai/decisions/...) in the Exceptions row" $ProfileRel
            }
        } else {
            Add-Check 'profile.shape' 'PASS' "App shape: $shapeName" $ProfileRel
        }
    }

    # Who uses it, protected or public, UI kit
    $whoRow = Get-Row $P 'who uses it'
    if ($whoRow -and $whoRow.Answer -notmatch 'REPLACE' -and $whoRow.Answer -ne '') { $Students = $whoRow.Answer -match '\bstudents?\b' }
    $protRow = Get-Row $P 'protected or public'
    if ($protRow -and $protRow.Answer -notmatch 'REPLACE' -and $protRow.Answer -ne '') { $Protected = $protRow.Answer -match '\bprotected\b' }
    # 'UI kit' row; older profiles have 'Desktop UI kit'. Unset means the standard's default: Tabler for anything with a
    # web side. Any other kit named here turns the Tabler checks off (ui-appearance.md, "Using your own UI kit").
    # The older row names the desktop app's kit only: a web side still uses Tabler, whatever it says.
    $kit = (Get-Answer $P 'ui kit').Trim()
    $desktopRowOnly = $false
    if (-not $kit) { $kit = (Get-Answer $P 'desktop ui kit').Trim(); $desktopRowOnly = [bool]$kit }
    $kitSet = $kit -and $kit -notmatch 'REPLACE' -and $kit -notmatch '^n/?a$'
    $hasWebSide = ($Shape -eq 'web') -or ($Shape -eq 'webdesktop')
    $TablerKit = ($kit -match 'tabler') -or ($hasWebSide -and (-not $kitSet -or $desktopRowOnly))
    if ($kitSet) { $KitName = $kit }
}

$HasDesktop = ($Shape -eq 'desktop') -or ($Shape -eq 'webdesktop') -or (@($ProjFiles | Where-Object { $_ -match '(^|/)src-tauri/tauri\.conf\.json$' }).Count -gt 0)
$HasWeb = ($Shape -eq 'web') -or ($Shape -eq 'webdesktop') -or ($PhpFiles.Count -gt 0)

# ---------- 2. playbook sync ----------

$stdReadme = Join-Path $TargetFull '.ai/standards/README.md'
if (Test-Path -LiteralPath $stdReadme) { Add-Check 'playbook.synced' 'PASS' 'Standards are synced into .ai/standards/' '.ai/standards/README.md' }
else { Add-Check 'playbook.synced' 'FAIL' 'Standards not synced: run scripts/sync-playbook.ps1 -Target <project>' '.ai/standards/README.md' }

$pvFile = Join-Path $TargetFull '.ai/PLAYBOOK_VERSION'
if (-not (Test-Path -LiteralPath $pvFile)) {
    Add-Check 'playbook.version' 'FAIL' 'No .ai/PLAYBOOK_VERSION: run scripts/sync-playbook.ps1 -Target <project>' '.ai/PLAYBOOK_VERSION'
} else {
    $projPv = ([IO.File]::ReadAllText($pvFile)).Trim()
    if ($script:PlaybookVersion -eq 'unknown') {
        Add-Check 'playbook.version' 'SKIP' "Project synced from playbook $projPv; the playbook's own version is unknown (not a git checkout)" '.ai/PLAYBOOK_VERSION'
    } elseif ($projPv -eq $script:PlaybookVersion) {
        Add-Check 'playbook.version' 'PASS' "Synced from the current playbook ($projPv)" '.ai/PLAYBOOK_VERSION'
    } else {
        $ref = $projPv
        if ($projPv -match '-g([0-9a-f]{7,40})$') { $ref = $Matches[1] }
        $null = Invoke-GitLines $Playbook @('cat-file', '-e', ('{0}^{{commit}}' -f $ref))
        if ($script:GitExit -ne 0) {
            Add-Check 'playbook.version' 'WARN' "Synced from playbook '$projPv', which is not in the playbook's history (current $($script:PlaybookVersion)): re-sync" '.ai/PLAYBOOK_VERSION'
        } else {
            $null = Invoke-GitLines $Playbook @('merge-base', '--is-ancestor', $ref, 'HEAD')
            if ($script:GitExit -eq 0) {
                Add-Check 'playbook.version' 'WARN' "Synced from an older playbook ($projPv; current $($script:PlaybookVersion)): re-sync with scripts/sync-playbook.ps1" '.ai/PLAYBOOK_VERSION'
            } else {
                Add-Check 'playbook.version' 'WARN' "Synced from playbook $projPv, which is not an ancestor of the current checkout ($($script:PlaybookVersion))" '.ai/PLAYBOOK_VERSION'
            }
        }
    }
}

# ---------- 3. version agreement and release notes ----------

$verSources = New-Object System.Collections.ArrayList
foreach ($f in @($ProjFiles | Where-Object { $_ -match '(^|/)tauri\.conf\.json$' })) {
    try { $j = (Get-Text $f) | ConvertFrom-Json; if ($j.version -and $j.version -match '^\d+\.\d+\.\d+') { [void]$verSources.Add([pscustomobject]@{ File = $f; Version = $j.version }) } } catch { Add-Check 'version.agree' 'WARN' 'Could not read tauri.conf.json as JSON' $f }
}
foreach ($f in @($ProjFiles | Where-Object { (Get-Name $_) -eq 'package.json' })) {
    try { $j = (Get-Text $f) | ConvertFrom-Json; if ($j.version) { [void]$verSources.Add([pscustomobject]@{ File = $f; Version = $j.version }) } } catch { Add-Check 'version.agree' 'WARN' 'Could not read package.json as JSON' $f }
}
foreach ($f in @($ProjFiles | Where-Object { (Get-Name $_) -eq 'Cargo.toml' })) {
    $section = ''
    foreach ($l in (Get-Lines $f)) {
        if ($l -match '^\s*\[([^\]]+)\]') { $section = $Matches[1].Trim(); continue }
        if (($section -eq 'package' -or $section -eq 'workspace.package') -and $l -match '^\s*version\s*=\s*"([^"]+)"') {
            [void]$verSources.Add([pscustomobject]@{ File = $f; Version = $Matches[1] })
        }
    }
}
$profVer = Get-Answer $P 'version'
if ($profVer -match '(\d+\.\d+\.\d+)') { [void]$verSources.Add([pscustomobject]@{ File = $ProfileRel; Version = $Matches[1] }) }

$ProductVersion = $null
if ($verSources.Count -eq 0) {
    Add-Check 'version.agree' 'SKIP' 'No tauri.conf.json, Cargo.toml or package.json version found'
} else {
    $distinct = @($verSources | ForEach-Object { $_.Version } | Select-Object -Unique)
    if ($distinct.Count -eq 1) {
        $ProductVersion = $distinct[0]
        Add-Check 'version.agree' 'PASS' "One version everywhere: $ProductVersion ($($verSources.Count) places)" (Format-FileList @($verSources | ForEach-Object { $_.File }))
    } else {
        $detail = ($verSources | ForEach-Object { "$($_.File)=$($_.Version)" }) -join ', '
        Add-Check 'version.agree' 'FAIL' "Versions disagree: $detail" (Format-FileList @($verSources | ForEach-Object { $_.File }))
        $ProductVersion = $verSources[0].Version
    }
}
$rnRel = 'docs/RELEASE-NOTES.md'
if ($ProductVersion) {
    $rn = Get-Text $rnRel
    if ($null -eq $rn) { Add-Check 'version.release-notes' 'FAIL' "No docs/RELEASE-NOTES.md: write the $ProductVersion section before the build" $rnRel }
    elseif ($rn -match ('(?m)^##\s+\[?v?' + [regex]::Escape($ProductVersion) + '\]?(\s|$)')) { Add-Check 'version.release-notes' 'PASS' "Release notes have a ## $ProductVersion section" $rnRel }
    else { Add-Check 'version.release-notes' 'FAIL' "Release notes have no '## $ProductVersion' section: write it before the build" $rnRel }
} else {
    Add-Check 'version.release-notes' 'SKIP' 'No product version found to look up'
}

# ---------- 4. tracking docs ----------

$docs = @('CLAUDE.md', 'GEMINI.md', 'docs/CLAUDE-RESUME.txt', 'docs/SESSION.md', 'docs/CURRENT-STATUS.md', 'docs/CHANGELOG.md',
    'docs/RELEASE-NOTES.md', 'docs/VERSIONING.md', 'docs/DATA-INVENTORY.md')
$missingDocs = @($docs | Where-Object { -not (Test-Path -LiteralPath (Join-Path $TargetFull $_) -PathType Leaf) })
if ($missingDocs.Count -eq 0) { Add-Check 'docs.tracking' 'PASS' "All $($docs.Count) tracking docs present" }
else { Add-Check 'docs.tracking' 'FAIL' "Missing tracking docs: $($missingDocs -join ', ')" ($missingDocs[0]) }

function Get-MdSection([string]$Text, [string]$Heading) {
    $m = [regex]::Match($Text, '(?ms)^##\s+' + [regex]::Escape($Heading) + '\s*$(.*?)(?=^##\s|\z)')
    # Each file names the other ("keep identical to GEMINI.md"), so comments and the two file names are ignored.
    if ($m.Success) { return ((($m.Groups[1].Value -replace '(?s)<!--.*?-->', '' -replace '(CLAUDE|GEMINI)\.md', 'X.md') -replace '\s+', ' ').Trim()) }
    return $null
}
$cl = Get-Text 'CLAUDE.md'; $gm = Get-Text 'GEMINI.md'
if ($null -ne $cl -and $null -ne $gm) {
    $diffs = @(); $absent = @()
    foreach ($h in @('Project Overview', 'Tech Stack', 'Conventions')) {
        $a = Get-MdSection $cl $h; $b = Get-MdSection $gm $h
        if ($null -eq $a -or $null -eq $b) { $absent += $h } elseif ($a -ne $b) { $diffs += $h }
    }
    if ($diffs.Count -gt 0) { Add-Check 'docs.claude-gemini' 'WARN' "CLAUDE.md and GEMINI.md differ in: $($diffs -join ', ') (keep them identical)" 'GEMINI.md' }
    elseif ($absent.Count -gt 0) { Add-Check 'docs.claude-gemini' 'WARN' "CLAUDE.md or GEMINI.md has no '## $($absent -join "', '## ")' section to compare" 'CLAUDE.md' }
    else { Add-Check 'docs.claude-gemini' 'PASS' 'CLAUDE.md and GEMINI.md agree on Project Overview, Tech Stack and Conventions' }
}
$inv = Get-Text 'docs/DATA-INVENTORY.md'
if ($null -ne $inv) {
    if ($inv -match '(?i)\b(days?|months?|years?|retention|kept for|purge|not stored)\b') { Add-Check 'docs.data-inventory' 'PASS' 'Data inventory states how long data is kept' 'docs/DATA-INVENTORY.md' }
    else { Add-Check 'docs.data-inventory' 'WARN' 'Data inventory does not say how long each data type is kept' 'docs/DATA-INVENTORY.md' }
}

# ---------- 5. secrets ----------

if (-not $IsGit) {
    Add-Check 'secrets.env-tracked' 'WARN' 'Not a git repository: cannot check which files are tracked (all files were scanned instead)'
} else {
    $envTracked = @($Tracked | Where-Object { (Get-Name $_) -match '^\.env(\..+)?$' -and (Get-Name $_) -notmatch '\.example$' })
    if ($envTracked.Count -gt 0) { Add-Check 'secrets.env-tracked' 'FAIL' "A .env file is tracked by git: remove it from Git (git rm --cached) and rotate its secrets" (Format-FileList $envTracked) }
    else { Add-Check 'secrets.env-tracked' 'PASS' 'No .env files tracked by git' }
}
$giPath = Join-Path $TargetFull '.gitignore'
if (-not (Test-Path -LiteralPath $giPath)) {
    Add-Check 'secrets.gitignore' 'FAIL' 'No .gitignore: add .env, .env.* and !.env.example' '.gitignore'
} else {
    $uncovered = @()
    if ($IsGit) {
        foreach ($probe in @('.env', '.env.local', '.env.production')) {
            $null = Invoke-GitLines $TargetFull @('check-ignore', '-q', '--no-index', $probe)
            if ($script:GitExit -ne 0) { $uncovered += $probe }
        }
    } else {
        $gi = @(Get-Lines '.gitignore' | ForEach-Object { $_.Trim() })
        if (-not ($gi -contains '.env' -or $gi -contains '/.env')) { $uncovered += '.env' }
        if (-not ($gi -contains '.env.*' -or $gi -contains '/.env.*' -or $gi -contains '.env*')) { $uncovered += '.env.local' }
    }
    if ($uncovered.Count -eq 0) { Add-Check 'secrets.gitignore' 'PASS' '.gitignore covers .env and .env.*' '.gitignore' }
    else { Add-Check 'secrets.gitignore' 'FAIL' ".gitignore does not cover: $($uncovered -join ', ') (add .env, .env.* and !.env.example)" '.gitignore' }
}

$keyFiles = @($SecretScanFiles | Where-Object { @('.pfx', '.p12', '.key', '.jks', '.keystore') -contains (Get-Ext $_) })
$pkHits = @(Find-InFiles $SecretScanFiles '-----BEGIN ([A-Z0-9]+ )*PRIVATE KEY-----' -CaseSensitive)
$pemHits = @(Find-InFiles $SecretScanFiles '-----BEGIN (CERTIFICATE|PUBLIC KEY|PGP)' -CaseSensitive)
if ($keyFiles.Count -gt 0 -or $pkHits.Count -gt 0) {
    $where = @($keyFiles) + @($pkHits | ForEach-Object { "$($_.File):$($_.Line)" })
    Add-Check 'secrets.private-keys' 'FAIL' 'Private key material in the repository: remove it and replace the key' (Format-FileList $where)
} else {
    Add-Check 'secrets.private-keys' 'PASS' 'No private keys or key files'
}
if ($pemHits.Count -gt 0) { Add-Check 'secrets.pem' 'WARN' 'A certificate or public key block is in the repository: make sure it is meant to be public' (Format-Hits $pemHits) }

$allow = @($V.thumbprintAllowList | ForEach-Object { $_.ToLower() })
$hexHits = @(Find-InFiles $SecretScanFiles '(?<![0-9A-Fa-f])[0-9A-Fa-f]{40}(?![0-9A-Fa-f])')
$thumbFail = New-Object System.Collections.ArrayList
$thumbWarn = New-Object System.Collections.ArrayList
$thumbPinned = New-Object System.Collections.ArrayList
foreach ($h in $hexHits) {
    # A deliberate public verification pin (an installer that refuses a swapped certificate, a guide that shows the value to
    # compare) is marked on its own line with "public-pin", in a comment. It is listed in the PASS line, never hidden.
    if ($h.Text -match '(?i)\bpublic-pin\b') { [void]$thumbPinned.Add($h); continue }
    foreach ($m in [regex]::Matches($h.Text, '(?<![0-9A-Fa-f])[0-9A-Fa-f]{40}(?![0-9A-Fa-f])')) {
        $val = $m.Value.ToLower()
        if ($allow -contains $val -or $val -match '^(.)\1+$' -or $val -match '^(0123456789abcdef)') { continue }
        if ($h.Text -match '(?i)thumb|cert|sign|sha-?1|/sha1') { [void]$thumbFail.Add($h) } else { [void]$thumbWarn.Add($h) }
        break
    }
}
if ($thumbFail.Count -gt 0) { Add-Check 'secrets.thumbprints' 'FAIL' 'A certificate thumbprint (40 hex characters) is in the repository: use a placeholder and an environment variable' (Format-Hits $thumbFail) }
elseif ($thumbWarn.Count -gt 0) { Add-Check 'secrets.thumbprints' 'WARN' 'A 40-hex value is in the repository: a thumbprint or a commit hash? Check it (allow-list: versions.json thumbprintAllowList)' (Format-Hits $thumbWarn) }
elseif ($thumbPinned.Count -gt 0) { Add-Check 'secrets.thumbprints' 'PASS' "No certificate thumbprints except $($thumbPinned.Count) line(s) marked public-pin" (Format-Hits $thumbPinned) }
else { Add-Check 'secrets.thumbprints' 'PASS' 'No certificate thumbprints' }

# TrustServerCertificate=yes (or the dev switch) only in files clearly marked local development.
function Test-LocalDevFile([string]$Rel) {
    if ($Rel -match '(?i)(^|/)(dev|local-dev|local|docker-dev)(/|$)|(?i)(\.dev\.|dev-only|local-dev|\.local\.)') { return $true }
    $head = (Get-Lines $Rel | Select-Object -First 12) -join "`n"
    return ($head -match '(?i)local development only|local-dev only|dev[- ]only|for local development')
}
$trustHits = @(Find-InFiles $CodeFiles '(?i)(TrustServerCertificate\s*(=|=>|:)\s*["'']?(yes|true|1)\b|dev_trust_server_certificate\s*=\s*["'']?(1|yes|true)\b)' -SkipCommentLines)
$trustBad = @($trustHits | Where-Object { -not (Test-LocalDevFile $_.File) })
$trustDev = @($trustHits | Where-Object { Test-LocalDevFile $_.File })
if ($trustBad.Count -gt 0) { Add-Check 'secrets.trust-cert' 'FAIL' 'TrustServerCertificate=yes outside a file marked local-dev: use TrustServerCertificate=no and connect by host name' (Format-Hits $trustBad) }
elseif ($trustDev.Count -gt 0) { Add-Check 'secrets.trust-cert' 'PASS' "TrustServerCertificate is relaxed only in local-dev files ($(Format-FileList @($trustDev | ForEach-Object { $_.File })))" }
else { Add-Check 'secrets.trust-cert' 'PASS' 'No TrustServerCertificate=yes' }
$encHits = @(Find-InFiles $CodeFiles '(?i)\bEncrypt\s*(=|=>|:)\s*["'']?(no|false|optional|0)\b')
if ($encHits.Count -gt 0) { Add-Check 'secrets.encrypt' 'FAIL' 'A database connection turns encryption off (Encrypt=no): use Encrypt=yes' (Format-Hits $encHits) }

# ---------- 6. identity ----------

$secretPattern = '(?i)\b(client_secret|cookie_secret|OAUTH2_PROXY_CLIENT_SECRET|OAUTH2_PROXY_COOKIE_SECRET|AZURE_CLIENT_SECRET|ENTRA_CLIENT_SECRET|KANIDM_[A-Z_]*(SECRET|TOKEN|PASSWORD))\s*[:=]\s*["'']?([^"''\s#;,]+)'
$idSecretHits = New-Object System.Collections.ArrayList
foreach ($h in (Find-InFiles $SecretScanFiles $secretPattern)) {
    $m = [regex]::Match($h.Text, $secretPattern)
    $val = $m.Groups[3].Value
    if ($val -match '^[A-Za-z0-9+/=_\-~]{16,}$' -and $val -match '[0-9]' -and $val -match '[A-Za-z]' -and $val -notmatch '(?i)REPLACE|example|changeme|placeholder|x{6,}') { [void]$idSecretHits.Add($h) }
}
if ($idSecretHits.Count -gt 0) { Add-Check 'identity.secrets' 'FAIL' 'A sign-in client or cookie secret is written in the repository: move it to a root-only file on the host' (Format-Hits $idSecretHits) }
else { Add-Check 'identity.secrets' 'PASS' 'No sign-in provider secrets in the repository' }

$idCodeFiles = @($CodeFiles | Where-Object { @('.php', '.ts', '.tsx', '.js', '.jsx', '.rs') -contains (Get-Ext $_) })
if ($Org -eq 'orga') {
    if ($Protected) {
        $urlHits = @(Find-InFiles $idCodeFiles '(?i)https://login\.microsoftonline\.com/[0-9a-f-]{36}|https?://[A-Za-z0-9.-]+/oauth2/openid/[A-Za-z0-9_-]+' -SkipCommentLines |
            Where-Object { $_.Text -notmatch '(?i)REPLACE|example|localhost' })
        if ($urlHits.Count -gt 0) { Add-Check 'identity.config' 'FAIL' 'A sign-in provider address is typed into code: read it from config (identity.md)' (Format-Hits $urlHits) }
        else { Add-Check 'identity.config' 'PASS' 'No sign-in provider addresses typed into code (provider comes from config)' }
    } else {
        Add-Check 'identity.config' 'SKIP' 'Public app: no sign-in'
    }
}

if ($Org -eq 'orgb') {
    $kCode = @($CodeFiles | Where-Object { @('.php', '.phtml', '.js', '.ts', '.tsx', '.json', '.ini', '.conf') -contains (Get-Ext $_) })
    $ldap = @(Find-InFiles $kCode '\bldap_(bind|connect|sasl_bind|search|start_tls)\s*\(' -SkipCommentLines)
    $saml = @(Find-InFiles $kCode '(?i)OneLogin\\+Saml2|onelogin/php-saml|SimpleSAML|simplesamlphp|LightSaml|lightsaml/' -SkipCommentLines)
    if ($ldap.Count -gt 0 -or $saml.Count -gt 0) {
        $all = @($ldap) + @($saml)
        Add-Check 'orgb.no-own-signin' 'FAIL' 'LDAP or SAML code in the app: Org B sign-in belongs to the portal; read its session instead' (Format-Hits $all)
    } else { Add-Check 'orgb.no-own-signin' 'PASS' 'No LDAP or SAML code (sign-in stays with the portal)' }
    $kan = @(Find-InFiles $kCode '(?i)kanidm' -SkipCommentLines)
    if ($kan.Count -gt 0) { Add-Check 'orgb.no-kanidm' 'FAIL' 'Kanidm is never used at Org B' (Format-Hits $kan) }
    $loginPages = @($PhpFiles | Where-Object { (Get-Name $_) -match '^(login|signin|sign-in|logon)\.php$' })
    if ($loginPages.Count -gt 0) { Add-Check 'orgb.no-login-page' 'WARN' 'A login page in a Org B app: protected apps sit behind the portal and have no login page' (Format-FileList $loginPages) }
    if ($Protected) {
        $cep = @(Find-InFiles $PhpFiles 'restricted_user')
        if ($cep.Count -gt 0) { Add-Check 'orgb.deny-cep' 'PASS' "Code handles restricted_user (check it denies access): $(Format-Hits $cep 2)" }
        else { Add-Check 'orgb.deny-cep' 'FAIL' 'Protected app: no code denies usertype restricted_user (restricted users have no access to protected apps)' }
        $emp = @(Find-InFiles $PhpFiles 'person_id')
        if ($emp.Count -gt 0) { Add-Check 'orgb.person_id' 'PASS' 'Role checks use the session person ID (person_id)' }
        else { Add-Check 'orgb.person_id' 'WARN' 'No person_id in the PHP code: identify people by the session person ID and check roles on the server' }
    } else {
        Add-Check 'orgb.deny-cep' 'SKIP' 'Public app: no sign-in, so no restricted-user check'
    }
}

# ---------- 7. Tabler, CDN, colours, fonts ----------

$tablerCss = @($ProjFiles | Where-Object { (Get-Name $_) -eq 'tabler.min.css' })
if ($TablerKit) {
    if ($tablerCss.Count -eq 0) {
        Add-Check 'tabler.assets' 'FAIL' 'UI kit is Tabler but tabler.min.css is not in the project: copy the built files into the project (ui-appearance.md)'
    } else {
        Add-Check 'tabler.assets' 'PASS' "Tabler served from the project ($(Format-FileList $tablerCss 3))"
        $profTabler = Get-Answer $P 'ui kit version'
        if (-not $profTabler) { $profTabler = Get-Answer $P 'tabler version' }
        $pinned = $V.tabler.version
        $verBad = @()
        foreach ($f in $tablerCss) {
            $head = (Get-Text $f)
            if ($null -ne $head -and $head.Length -gt 600) { $head = $head.Substring(0, 600) }
            if ($head -match 'Tabler v(\d+\.\d+(\.\d+)?)') {
                $fv = $Matches[1]
                if (-not $fv.StartsWith($pinned)) { $verBad += "$f is Tabler $fv (standard: $pinned)" }
                elseif ($profTabler -match '(\d+\.\d+\.\d+)' -and $Matches[1] -ne $fv) { $verBad += "$f is Tabler $fv but the profile says $($Matches[1])" }
            }
        }
        if ($profTabler -notmatch '\d+\.\d+') { Add-Check 'tabler.version' 'WARN' 'Profile does not record the Tabler version and where the files came from' $ProfileRel }
        elseif ($verBad.Count -gt 0) { Add-Check 'tabler.version' 'WARN' ($verBad -join '; ') $ProfileRel }
        else { Add-Check 'tabler.version' 'PASS' "Tabler files match the version in the profile ($pinned line)" $ProfileRel }
    }
} elseif ($ProfileOk) {
    Add-Check 'tabler.assets' 'SKIP' "UI kit is '$KitName', not Tabler: the Tabler checks do not apply. Add checks for your kit (scripts/README-check-standard.md, 'Adding a check')"
}

$cdnHits = @(Find-InFiles $ServedFiles '(?i)cdn\.jsdelivr\.net|unpkg\.com|cdnjs\.cloudflare\.com|https?://([\w-]+\.)*tabler\.io' -SkipCommentLines)
if ($cdnHits.Count -gt 0) { Add-Check 'assets.no-cdn' 'FAIL' 'A CDN is referenced: serve Tabler and other assets from the project (no CDN)' (Format-Hits $cdnHits) }
else { Add-Check 'assets.no-cdn' 'PASS' 'No CDN references in served files' }

$approved = @($V.approvedPrimaryColours | ForEach-Object { $_.ToLower() })
$removed = @($V.removedPrimaryColours | ForEach-Object { $_.ToLower() })
$colourFiles = @($CodeFiles | Where-Object { (Get-Name $_) -notmatch '^tabler' })
$badColours = New-Object System.Collections.ArrayList
$seenColours = @{}
foreach ($f in $colourFiles) {
    $lines = Get-Lines $f
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $m = [regex]::Match($lines[$i], '(?i)theme-primary')
        if (-not $m.Success) { continue }
        $chunk = $lines[$i].Substring($m.Index + $m.Length)
        $depth = ([regex]::Matches($chunk, '[\[\(\{]').Count) - ([regex]::Matches($chunk, '[\]\)\}]').Count)
        $j = $i
        while ($depth -gt 0 -and $j -lt [Math]::Min($lines.Count - 1, $i + 40)) {
            $j++
            $chunk += "`n" + $lines[$j]
            $depth += ([regex]::Matches($lines[$j], '[\[\(\{]').Count) - ([regex]::Matches($lines[$j], '[\]\)\}]').Count)
        }
        $tokens = @([regex]::Matches($chunk, 'N?["'']([A-Za-z]+)["'']') | ForEach-Object { $_.Groups[1].Value.ToLower() })
        $plain = [regex]::Match($lines[$i], '(?i)theme-primary\s*[:=]\s*([A-Za-z]+)\s*$')
        if ($plain.Success) { $tokens += $plain.Groups[1].Value.ToLower() }
        foreach ($t in $tokens) {
            if ($removed -contains $t) { [void]$badColours.Add([pscustomobject]@{ File = $f; Line = $i + 1; Colour = $t }) }
            elseif ($approved -contains $t) { $seenColours[$t] = $true }
        }
    }
}
if ($badColours.Count -gt 0) {
    $list = ($badColours | Select-Object -First 3 | ForEach-Object { "$($_.Colour) at $($_.File):$($_.Line)" }) -join ', '
    Add-Check 'colours.primary' 'FAIL' "theme-primary uses a colour that is not approved ($list); allowed: $($approved -join ', ')" ($badColours[0].File)
} elseif ($seenColours.Count -gt 0) {
    Add-Check 'colours.primary' 'PASS' "theme-primary values are all approved ($((@($seenColours.Keys) | Sort-Object) -join ', '))"
} else {
    Add-Check 'colours.primary' 'PASS' 'No theme-primary values set in code, config or SQL'
}

$fontHits = @(Find-InFiles $CodeFiles '(?i)fonts\.googleapis\.com|fonts\.gstatic\.com' -SkipCommentLines)
if ($Org -eq 'orga') {
    if ($Students) {
        $who = if ((Get-Row $P 'who uses it') -and (Get-Answer $P 'who uses it') -match 'REPLACE') { 'students may use it (profile not filled in)' } else { 'students use it' }
        if ($fontHits.Count -gt 0) { Add-Check 'fonts.students' 'FAIL' "Google Fonts referenced and $who`: serve fonts from the app or our own server" (Format-Hits $fontHits) }
        else { Add-Check 'fonts.students' 'PASS' "No third-party font calls ($who)" }
    } else {
        if ($fontHits.Count -gt 0) { Add-Check 'fonts.students' 'PASS' 'Google Fonts used; allowed because the profile says staff only' (Format-Hits $fontHits) }
        else { Add-Check 'fonts.students' 'PASS' 'No third-party font calls (staff-only app)' }
    }
} elseif ($Org -eq 'orgb') {
    Add-Check 'fonts.students' 'SKIP' 'Student font rule is Org A-only'
}

# ---------- 8. SQL ----------

function Remove-SqlNoise([string]$Text) {
    # Blanks comments and string literals, keeping line breaks so line numbers stay right.
    return [regex]::Replace($Text, "--[^\n]*|/\*[\s\S]*?\*/|N?'(?:[^']|'')*'", {
            param($m)
            $nl = ([regex]::Matches($m.Value, "`n")).Count
            if ($m.Value.StartsWith('--') -or $m.Value.StartsWith('/*')) { return ("`n" * $nl) }
            return ("''" + ("`n" * $nl))
        })
}

if ($PhpFiles.Count -gt 0 -and $Postgres) {
    # PostgreSQL organizations: queries are prepared, with ? or :name parameters. A request value ($_GET, $_POST ...)
    # put into SQL fails. Any other variable put into SQL (often a table name or a WHERE part from an allow-list) is a
    # WARN: a person confirms that it can only be a fixed value. $1 parameters are not variables.
    $sqlShape = '(?i)\bSELECT\b.*\bFROM\b|\bINSERT\s+INTO\b|\bUPDATE\s+\S+\s+SET\b|\bDELETE\s+FROM\b|\bWITH\s+\w+\s+AS\s*\('
    $requestVar = '\$_(GET|POST|REQUEST|COOKIE|SERVER|FILES)\b'
    $failHits = New-Object System.Collections.ArrayList
    $warnHits = New-Object System.Collections.ArrayList
    foreach ($f in $PhpFiles) {
        $lines = Get-Lines $f
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $l = $lines[$i]
            if ($l -match '^\s*(//|#|\*|/\*)') { continue }
            $pgQuery = $l -match '(?i)\bpg_(query|send_query)\s*\('
            $sqlDq = @([regex]::Matches($l, '"(?:[^"\\]|\\.)*"') | Where-Object { $_.Value -match $sqlShape -and $_.Value -match '\$[A-Za-z_]|\{\$' })
            $sqlJoin = ($l -match "[`"']\s*\.\s*\$[A-Za-z_]") -and (@([regex]::Matches($l, "'(?:[^'\\]|\\.)*'|`"(?:[^`"\\]|\\.)*`"") | Where-Object { $_.Value -match $sqlShape }).Count -gt 0)
            if (-not ($pgQuery -or $sqlDq.Count -gt 0 -or $sqlJoin)) { continue }
            $hit = [pscustomobject]@{ File = $f; Line = $i + 1; Text = $l.Trim() }
            if ($l -match $requestVar) { [void]$failHits.Add($hit) } else { [void]$warnHits.Add($hit) }
        }
    }
    if ($failHits.Count -gt 0) { Add-Check 'sql.php-prepared' 'FAIL' 'PHP puts a request value ($_GET, $_POST ...) into SQL: pass it as a ? or :name parameter' (Format-Hits $failHits) }
    if ($warnHits.Count -gt 0) { Add-Check 'sql.php-prepared' 'WARN' 'PHP puts a variable into SQL (or calls pg_query): make sure that it can only be a fixed value or an allow-listed name, or use a parameter' (Format-Hits $warnHits) }
    if ($failHits.Count -eq 0 -and $warnHits.Count -eq 0) { Add-Check 'sql.php-prepared' 'PASS' "No SQL built from variables ($($PhpFiles.Count) PHP files): queries use parameters" }
} elseif ($PhpFiles.Count -gt 0) {
    $rawHits = New-Object System.Collections.ArrayList
    $tok = '(?<c>//[^\n]*|#(?!\[)[^\n]*|/\*[\s\S]*?\*/)|(?<hd><<<\s*[''"]?(?<id>[A-Za-z_]\w*)[''"]?\r?\n[\s\S]*?\r?\n\s*\k<id>\b)|(?<s>''(?:[^''\\]|\\.)*''|"(?:[^"\\]|\\.)*")'
    $sqlUpper = '(?-i)\bSELECT\s+[\s\S]+?\s+FROM\s+[\w\[]|\bINSERT\s+INTO\b|\bUPDATE\s+[\w.\[\]]+\s+SET\b|\bDELETE\s+FROM\b|\bMERGE\s+(INTO\s+)?[\w.\[\]]+[\s\S]*?\bUSING\b|\bTRUNCATE\s+TABLE\b'
    $sqlLower = '(?-i)\bselect\s+[\s\S]+?\s+from\s+[\w\[]|\binsert\s+into\b|\bupdate\s+[\w.\[\]]+\s+set\b|\bdelete\s+from\b|\bmerge\s+(into\s+)?[\w.\[\]]+[\s\S]*?\busing\b|\btruncate\s+table\b'
    foreach ($f in $PhpFiles) {
        $t = Get-Text $f
        if ($null -eq $t) { continue }
        foreach ($m in [regex]::Matches($t, $tok)) {
            if ($m.Groups['c'].Success) { continue }
            $s = $m.Value
            if ($s -match '^\s*[''"]?\s*EXEC(UTE)?\s') { continue }
            if ([regex]::IsMatch($s, $sqlUpper) -or [regex]::IsMatch($s, $sqlLower) -or [regex]::IsMatch($s, '(?-i)^[''"]\s*(SELECT|INSERT|UPDATE|DELETE|MERGE)\s')) {
                $line = ([regex]::Matches($t.Substring(0, $m.Index), "`n")).Count + 1
                [void]$rawHits.Add([pscustomobject]@{ File = $f; Line = $line })
            }
        }
    }
    if ($rawHits.Count -gt 0) { Add-Check 'sql.php-procs-only' 'FAIL' 'PHP builds a raw SELECT/INSERT/UPDATE/DELETE/MERGE: call a stored procedure (EXEC) instead' (Format-Hits $rawHits) }
    else { Add-Check 'sql.php-procs-only' 'PASS' "PHP calls stored procedures only ($($PhpFiles.Count) PHP files)" }
}

$TestSql = @($SqlFiles | Where-Object { (Get-Name $_) -match '(?i)test' })
# SQLite schema files (versioned with PRAGMA user_version, or naming SQLite) are not SQL Server migrations.
$MigSql = @($SqlFiles | Where-Object { (Get-Name $_) -notmatch '(?i)test' -and ((Get-Text $_) -notmatch '(?i)\bPRAGMA\b|\bsqlite\b') })
if ($SqlFiles.Count -eq 0) {
    if ($HasWeb) { Add-Check 'sql.migrations' 'SKIP' 'No .sql files in the project' }
} else {
    $migFail = New-Object System.Collections.ArrayList
    $migWarn = New-Object System.Collections.ArrayList
    foreach ($f in $MigSql) {
        $raw = Get-Text $f
        if ($null -eq $raw) { continue }
        $lines = (Remove-SqlNoise $raw) -split "`r?`n"
        for ($i = 0; $i -lt $lines.Count; $i++) {
            $l = $lines[$i]
            $ctxStart = [Math]::Max(0, $i - 3)
            $ctx = ($lines[$ctxStart..$i]) -join ' '
            if ($l -match '(?i)\bCREATE\s+TABLE\s+(?!#)') {
                if ($ctx -notmatch '(?i)IF\s+OBJECT_ID\s*\([^)]*\)\s+IS\s+NULL|IF\s+NOT\s+EXISTS') { [void]$migFail.Add([pscustomobject]@{ File = $f; Line = $i + 1; Why = $(if ($Postgres) { 'CREATE TABLE without IF NOT EXISTS' } else { 'CREATE TABLE without IF OBJECT_ID ... IS NULL' }) }) }
            }
            if ($l -match '(?i)\bCREATE\s+(PROC|PROCEDURE|FUNCTION|VIEW|TRIGGER)\b') {
                [void]$migFail.Add([pscustomobject]@{ File = $f; Line = $i + 1; Why = $(if ($Postgres) { 'CREATE without OR REPLACE' } else { 'CREATE without OR ALTER' }) })
            }
            # Column adds need a guard somewhere earlier in the same batch (since the last GO). Constraint adds are
            # usually guarded by an existence check on the constraint, so they are not judged here.
            $batchStart = $i
            while ($batchStart -gt 0 -and $lines[$batchStart - 1] -notmatch '(?i)^\s*GO\s*$') { $batchStart-- }
            $batch = ($lines[$batchStart..$i]) -join ' '
            if ($l -match '(?i)\bALTER\s+TABLE\s+\S+\s+ADD\b(?!\s+CONSTRAINT\b)' -and $ctx -notmatch '(?i)COL_LENGTH|IF\s+NOT\s+EXISTS|IS\s+NULL' -and $batch -notmatch '(?i)COL_LENGTH|IF\s+NOT\s+EXISTS') {
                [void]$migWarn.Add([pscustomobject]@{ File = $f; Line = $i + 1; Why = 'ALTER TABLE ADD without a guard' })
            }
        }
    }
    if ($migFail.Count -gt 0) { Add-Check 'sql.migrations' 'FAIL' "Migrations must run twice safely: $($migFail[0].Why) $(if ($Postgres) { '(IF NOT EXISTS for tables, CREATE OR REPLACE for functions and views)' } else { '(IF OBJECT_ID ... IS NULL for tables, CREATE OR ALTER for procedures)' })" (Format-Hits $migFail) }
    elseif ($migWarn.Count -gt 0) { Add-Check 'sql.migrations' 'WARN' $(if ($Postgres) { 'ALTER TABLE ... ADD without IF NOT EXISTS: may fail on a second run' } else { 'ALTER TABLE ... ADD without an IF COL_LENGTH(...) IS NULL guard: may fail on a second run' }) (Format-Hits $migWarn) }
    else { Add-Check 'sql.migrations' 'PASS' "Migrations are idempotent ($($MigSql.Count) files)" }

    $rollback = @($TestSql | Where-Object { (Get-Text $_) -match '(?i)\bROLLBACK\b' })
    if ($rollback.Count -gt 0) { Add-Check 'sql.tests' 'PASS' "Test SQL rolls back ($(Format-FileList $rollback))" }
    elseif ($TestSql.Count -gt 0) { Add-Check 'sql.tests' 'FAIL' 'Test SQL file never rolls back: run tests in a transaction and ROLLBACK' (Format-FileList $TestSql) }
    else { Add-Check 'sql.tests' 'FAIL' 'No SQL test file (name containing "test") that runs in a transaction and rolls back' }

    $purgeProc = @($MigSql | Where-Object { (Get-Text $_) -match '(?i)CREATE\s+(OR\s+(ALTER|REPLACE)\s+)?(PROC(EDURE)?|FUNCTION)\s+[\w.\[\]]*purge' })
    $purgeSched = @($ProjFiles | Where-Object { ((Get-Ext $_) -eq '.timer' -or (Get-Name $_) -match '(?i)cron') -and ((Get-Name $_) -match '(?i)purge' -or (Get-Text $_) -match '(?i)purge') })
    if ($purgeProc.Count -gt 0 -and $purgeSched.Count -gt 0) { Add-Check 'sql.purge' 'PASS' "Purge procedure and schedule present ($(Format-FileList (@($purgeProc) + @($purgeSched))))" }
    elseif ($purgeProc.Count -gt 0) { Add-Check 'sql.purge' 'WARN' 'Purge procedure found but no schedule (systemd .timer or cron file) in the repo' ($purgeProc[0]) }
    else { Add-Check 'sql.purge' 'WARN' 'No purge procedure found: every data type needs a retention period and a scheduled purge' }
}

# ---------- 9. PHP version ----------

$phpSources = New-Object System.Collections.ArrayList
$profPhp = Get-Answer $P 'php version'
if ($profPhp -match '\b([89])\.(\d{1,2})\b') { [void]$phpSources.Add([pscustomobject]@{ File = $ProfileRel; Line = 0; Major = [int]$Matches[1]; Minor = [int]$Matches[2] }) }
$phpFileSet = @($CodeFiles | Where-Object {
        $n = Get-Name $_
        @('.sh', '.conf', '.ini', '.yml', '.yaml', '.service', '.example') -contains (Get-Ext $_) -or $n -like 'Dockerfile*' -or $n -like 'Containerfile*' -or $n -eq 'composer.json'
    })
$phpPatterns = @(
    '(?i)^\s*FROM\s+(?:\S+/)?php:([89])\.(\d+)',
    '(?i)image:\s*["'']?(?:\S+/)?php:([89])\.(\d+)',
    'php([89])\.(\d+)-fpm',
    '/etc/php/([89])\.(\d+)/',
    '(?i)^\s*(?:export\s+)?PHP_?V(?:ERSION)?\s*=\s*["'']?([89])\.(\d+)',
    '"php"\s*:\s*"[^"0-9]*([89])\.(\d+)'
)
foreach ($f in $phpFileSet) {
    $lines = Get-Lines $f
    for ($i = 0; $i -lt $lines.Count; $i++) {
        foreach ($pat in $phpPatterns) {
            $m = [regex]::Match($lines[$i], $pat)
            if ($m.Success) { [void]$phpSources.Add([pscustomobject]@{ File = $f; Line = $i + 1; Major = [int]$m.Groups[1].Value; Minor = [int]$m.Groups[2].Value }); break }
        }
    }
}
if ($phpSources.Count -eq 0) {
    # A web app in another language (Python, Node) says "None" in the profile and has no PHP files.
    if ($profPhp -match '^(?i)\s*(none|n/?a|no php)\b' -and $PhpFiles.Count -eq 0) { Add-Check 'php.version' 'SKIP' 'No PHP in this project (the profile says None)' }
    elseif ($HasWeb) { Add-Check 'php.version' 'WARN' 'Web app, but no PHP version is named in the profile, a Dockerfile, compose file or deploy file' $ProfileRel }
    else { Add-Check 'php.version' 'SKIP' 'No PHP in this project' }
} else {
    $phpExc = $false
    $excText = (Get-Answer $P 'exceptions')
    foreach ($m in [regex]::Matches($excText, '`([^`]+\.md)`|\]\(([^)]+\.md)\)')) {
        $l = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        foreach ($c in @($l, ".ai/decisions/$l")) { $tx = Get-Text ($c -replace '\\', '/'); if ($tx -and $tx -match '(?i)\bphp\b') { $phpExc = $true } }
    }
    $bad = New-Object System.Collections.ArrayList
    $badFile = $null
    $worst = 'PASS'
    $vers = @{}
    foreach ($s in $phpSources) {
        $r = Test-PhpRule $s.Major $s.Minor
        $vers["$($s.Major).$($s.Minor)"] = $true
        if ($r[0] -ne 'PASS') {
            $loc = if ($s.Line -gt 0) { "$($s.File):$($s.Line)" } else { $s.File }
            [void]$bad.Add("$($r[1]) at $loc")
            if (-not $badFile) { $badFile = $s.File }
            if ($r[0] -eq 'FAIL') { $worst = 'FAIL' } elseif ($worst -ne 'FAIL') { $worst = 'WARN' }
        }
    }
    $rule = "rule: $($V.php.minimum) or later, at most $($V.php.maxMinorsBehindNewest) minors behind $($V.php.newestRelease)"
    if ($worst -eq 'PASS') {
        Add-Check 'php.version' 'PASS' "PHP $((@($vers.Keys) | Sort-Object) -join ', ') in $($phpSources.Count) places meets the version rule ($rule)" (Format-FileList @($phpSources | ForEach-Object { $_.File }) 3)
    } else {
        $msg = ($bad | Select-Object -First 3) -join '; '
        if ($bad.Count -gt 3) { $msg += " (+$($bad.Count - 3) more)" }
        if ($worst -eq 'FAIL' -and $phpExc) { Add-Check 'php.version' 'WARN' "$msg ($rule). An exception decision mentions PHP" $ProfileRel }
        else { Add-Check 'php.version' $worst "$msg ($rule)" $badFile }
    }
}

# ---------- 10. desktop ----------

$capFiles = @($ProjFiles | Where-Object { $_ -match '(^|/)src-tauri/capabilities/[^/]+\.json$' })
$defaults = @($V.tauriDefaultPermissions)
if ($capFiles.Count -eq 0) {
    if ($HasDesktop) { Add-Check 'desktop.permissions' 'WARN' 'Desktop app but no src-tauri/capabilities/*.json found' }
} else {
    $decisionText = ''
    # The retrofit plan quotes these WARN lines (permission names included), so it never counts as a written reason.
    foreach ($d in @($AllFiles | Where-Object { $_ -like '.ai/decisions/*' -and $_ -ne $ProfileRel -and $_ -ne '.ai/decisions/retrofit-plan.md' })) { $decisionText += (Get-Text $d) + "`n" }
    foreach ($f in $capFiles) {
        $perms = @()
        try {
            $j = (Get-Text $f) | ConvertFrom-Json
            foreach ($p in @($j.permissions)) { if ($p -is [string]) { $perms += $p } elseif ($p.identifier) { $perms += $p.identifier } }
        } catch { Add-Check 'desktop.permissions' 'WARN' 'Could not read the capability file as JSON' $f; continue }
        $extra = @($perms | Where-Object { $defaults -notcontains $_ })
        $unexplained = @($extra | Where-Object { $decisionText.IndexOf($_) -lt 0 })
        if ($extra.Count -eq 0) { Add-Check 'desktop.permissions' 'PASS' "Only the default Tauri permissions ($($perms -join ', '))" $f }
        elseif ($unexplained.Count -eq 0) { Add-Check 'desktop.permissions' 'PASS' "Extra Tauri permissions have a written reason in .ai/decisions/: $($extra -join ', ')" $f }
        else { Add-Check 'desktop.permissions' 'WARN' "New Tauri permission needs a written reason (a decision in .ai/decisions/ naming it): $($unexplained -join ', ')" $f }
    }
}

if ($HasDesktop) {
    $sign = @($ProjFiles | Where-Object { $_ -match '(^|/)scripts/sign-file\.ps1$' })
    if ($sign.Count -eq 0) { Add-Check 'desktop.signing' 'WARN' 'No scripts/sign-file.ps1: every .exe and .msi is signed with an RFC 3161 timestamp (shape-desktop.md)' }
    else {
        $st = Get-Text $sign[0]
        if ($st -notmatch '(?i)/tr\b|timestamp') { Add-Check 'desktop.signing' 'WARN' 'sign-file.ps1 does not appear to add an RFC 3161 timestamp (/tr)' $sign[0] }
        elseif ($st -match 'REPLACE_WITH_CERTIFICATE_THUMBPRINT|REPLACE') { Add-Check 'desktop.signing' 'WARN' 'sign-file.ps1 still has the placeholder certificate thumbprint: set it, or set CODESIGN_THUMBPRINT on the build PC' $sign[0] }
        else { Add-Check 'desktop.signing' 'PASS' 'Signing script present with a timestamp server' $sign[0] }
    }
}

# Pinned versions (standards/versions.json). Departures need a written decision, so they warn.
$pinIssues = @(); $pinOk = @()
function Get-Major([string]$Spec) { if ($Spec -match '(\d+)(\.(\d+))?') { return $Matches[0] } return $null }
foreach ($f in @($ProjFiles | Where-Object { (Get-Name $_) -eq 'package.json' })) {
    try { $j = (Get-Text $f) | ConvertFrom-Json } catch { continue }
    $deps = @{}
    foreach ($sec in @($j.dependencies, $j.devDependencies)) { if ($sec) { foreach ($pr in $sec.PSObject.Properties) { $deps[$pr.Name] = [string]$pr.Value } } }
    $want = [ordered]@{ 'react' = $V.desktop.react; 'typescript' = $V.desktop.typescript; 'vite' = $V.desktop.vite; '@tauri-apps/api' = $V.desktop.tauri; '@tauri-apps/cli' = $V.desktop.tauri; 'lucide-react' = $V.desktop.lucideReact }
    foreach ($name in $want.Keys) {
        if (-not $deps.ContainsKey($name)) { continue }
        $spec = $deps[$name]; $pin = [string]$want[$name]
        $num = ($spec -replace '^[\^~>=<\s]+', '')
        if ($num -eq $pin -or $num.StartsWith("$pin.")) { $pinOk += "$name $pin" } else { $pinIssues += "$name $spec (standard $pin) in $f" }
    }
    if ($deps.ContainsKey('prettier')) {
        if ($deps['prettier'] -eq $V.desktop.prettier) { $pinOk += "prettier $($V.desktop.prettier)" } else { $pinIssues += "prettier $($deps['prettier']) (standard exactly $($V.desktop.prettier)) in $f" }
    }
    if ($j.engines -and $j.engines.node) { $n = $j.engines.node -replace '^[\^~>=<\s]+', ''; if (-not ($n -eq $V.desktop.node -or $n.StartsWith("$($V.desktop.node)."))) { $pinIssues += "node $($j.engines.node) (standard $($V.desktop.node)) in $f" } }
}
foreach ($f in @($ProjFiles | Where-Object { (Get-Name $_) -match '^\.(nvmrc|node-version)$' })) {
    $n = ((Get-Text $f) -replace '[v\s]', ''); if ($n -and -not ($n -eq $V.desktop.node -or $n.StartsWith("$($V.desktop.node)."))) { $pinIssues += "node $n (standard $($V.desktop.node)) in $f" }
}
foreach ($f in @($ProjFiles | Where-Object { (Get-Name $_) -eq 'Cargo.toml' })) {
    foreach ($l in (Get-Lines $f)) {
        if ($l -match '^\s*edition\s*=\s*"(\d+)"') { if ($Matches[1] -ne $V.desktop.rustEdition) { $pinIssues += "Rust edition $($Matches[1]) (standard $($V.desktop.rustEdition)) in $f" } else { $pinOk += "edition $($Matches[1])" } }
        if ($l -match '^\s*tauri\s*=\s*(\{[^}]*version\s*=\s*)?"([^"]+)"') { $tv = $Matches[2] -replace '^[\^~>=<\s]+', ''; if (-not ($tv -eq $V.desktop.tauri -or $tv.StartsWith("$($V.desktop.tauri).")) ) { $pinIssues += "tauri $tv (standard $($V.desktop.tauri)) in $f" } else { $pinOk += "tauri $($V.desktop.tauri)" } }
    }
}
foreach ($f in @($ProjFiles | Where-Object { (Get-Name $_) -match '^\.prettierrc(\.json)?$' })) {
    $pt = Get-Text $f
    if ($pt -match '"?printWidth"?\s*:\s*(\d+)') { if ([int]$Matches[1] -ne [int]$V.desktop.prettierPrintWidth) { $pinIssues += "Prettier printWidth $($Matches[1]) (standard $($V.desktop.prettierPrintWidth)) in $f" } else { $pinOk += "printWidth $($Matches[1])" } }
}
if ($pinIssues.Count -gt 0) { Add-Check 'pinned.versions' 'WARN' "Differs from the pinned versions (needs a written decision): $(($pinIssues | Select-Object -First 4) -join '; ')" 'standards/versions.json' }
elseif ($pinOk.Count -gt 0) { Add-Check 'pinned.versions' 'PASS' "Pinned versions match: $((@($pinOk | Select-Object -Unique)) -join ', ')" }
else { Add-Check 'pinned.versions' 'SKIP' 'No package.json, Cargo.toml or Prettier config to compare' }

# Code placeholders left behind (deploy examples are skipped: they are filled in on the host).
$phCode = @(Find-InFiles @($CodeFiles | Where-Object { (Get-Ext $_) -ne '.example' -and (Get-Name $_) -notmatch '\.example\.' -and $_ -notmatch '(?i)(^|/)docs/' }) '(?<!WITH\s)\bREPLACE(_[A-Z_]+)?\b(?!\s*\()' -CaseSensitive)
if ($phCode.Count -gt 0) { Add-Check 'placeholders.code' 'WARN' "REPLACE placeholders left in code or config ($($phCode.Count))" (Format-Hits $phCode) }

# ---------- the organization's own checks (org/checks.ps1) ----------

# Dot-sourced, so it sees every variable and helper above: $Org, $P, $Shape, $Protected, $Students, $HasWeb,
# $HasDesktop, $ProjFiles, $PhpFiles, Add-Check, Find-InFiles, Get-Text, Format-Hits and the rest.
$orgChecks = Join-Path $OrgDir 'checks.ps1'
if ($OrgDef -and $Org -eq $OrgDef.id -and (Test-Path -LiteralPath $orgChecks)) { . $orgChecks }

# ---------- 11. by hand (release checklist items a script cannot see) ----------

Add-Check 'manual.review' 'SKIP' 'By hand: a second tool reviewed the change, and the diff was scanned for secrets and real device names'
Add-Check 'manual.test-first' 'SKIP' 'By hand: the change went to the test site or the first Intune ring first'
if ($SqlFiles.Count -gt 0) {
    $loginRule = if ($Postgres) { 'each database role has only the grants it needs' } else { 'each login can run only its own procedures' }
    Add-Check 'manual.sql-logins' 'SKIP' "By hand: run the SQL test file on the test database ($loginRule)"
}
if ($HasWeb) { Add-Check 'manual.hosts' 'SKIP' 'By hand: run scripts/check-host.sh on each server (OS, SELinux/AppArmor, nginx -t, PHP, TLS, secrets modes, purge timer)' }
if ($HasDesktop) { Add-Check 'manual.intune' 'SKIP' 'By hand: installers signed with a timestamp; the release goes to the first Intune ring first' }
if ($Org -eq 'orga' -and $HasWeb) { Add-Check 'manual.backups' 'SKIP' 'By hand: nightly database backup, a restore test this month, Uptime Kuma alerts for every public name' }
if ($Org -eq 'orga' -and $Students) { Add-Check 'manual.student-screens' 'SKIP' 'By hand: student screens show plain status only (org-a.md)' }
if ($Org -eq 'orgb' -and $Protected) { Add-Check 'manual.orgb-roles' 'SKIP' 'By hand: roles read through a read-only stored procedure, global admins have full access' }

# ---------- 12. exception files ----------
# One file per exception: .ai/decisions/exception-<short-name>.md (template: templates/exception.md). Header lines
# before the first "## " section: Check, Kind (accepted | later), Until (for later), Approved by (<name>, <date>),
# Review by (<date>). A valid exception turns a FAIL or WARN with a listed id into ACCEPTED. An invalid or expired one
# hides nothing and adds a WARN; an id that has nothing failing adds exceptions.unused.

function ConvertTo-IsoDate([string]$Text) {
    # Returns a [datetime] for an exact YYYY-MM-DD, else $null.
    $d = [datetime]::MinValue
    if ($Text -match '^\d{4}-\d{2}-\d{2}$' -and
        [datetime]::TryParseExact($Text, 'yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$d)) { return $d }
    return $null
}

function Test-ExcPlaceholder([string]$Value) { return ($Value -cmatch '[<>]|\bREPLACE\b|YYYY|\bMM-DD\b') }

function Read-ExceptionFile([System.IO.FileInfo]$Item, [string]$Rel, [datetime]$Today) {
    $f = @{}
    $problems = New-Object System.Collections.ArrayList
    $lines = @()
    if ($Item.Attributes -band [IO.FileAttributes]::ReparsePoint) {
        [void]$problems.Add('the file is a link (symbolic link or junction); write the exception as a normal file inside the project')
    } elseif ($Item.Length -gt 64KB) {
        [void]$problems.Add('the file is larger than 64 KB; an exception file is a short note')
    } else {
        try { $lines = [IO.File]::ReadAllLines($Item.FullName) }
        catch { [void]$problems.Add("the file could not be read ($($_.Exception.GetType().Name))") }
    }
    $inComment = $false
    foreach ($raw in $lines) {
        # Text inside <!-- --> (the template's instructions) is not a header line, even across lines.
        $line = $raw
        if ($inComment) {
            $end = $line.IndexOf('-->')
            if ($end -lt 0) { continue }
            $line = $line.Substring($end + 3); $inComment = $false
        }
        $line = [regex]::Replace($line, '<!--.*?-->', '')
        $open = $line.IndexOf('<!--')
        if ($open -ge 0) { $line = $line.Substring(0, $open); $inComment = $true }
        if ($line -match '^\s*##\s') { break }
        $m = [regex]::Match($line, '^\s*(?:[-*]\s+)?(?:\*\*)?(check|kind|until|approved by|review by)(?:\*\*)?\s*:\s*(.*?)\s*$', 'IgnoreCase')
        if ($m.Success) {
            $k = $m.Groups[1].Value.ToLowerInvariant()
            # Strip bold markers and backticks around the value, and any control characters (they could disguise output).
            $v = (($m.Groups[2].Value -replace '^\*\*|\*\*$', '') -replace '`', '' -replace '[\x00-\x1F\x7F]', '').Trim()
            if ($v.Length -gt 200) { $v = $v.Substring(0, 200) }
            if ($f.ContainsKey($k)) { [void]$problems.Add("more than one '$($m.Groups[1].Value)' line (list several check ids on one Check line, comma-separated)") }
            else { $f[$k] = $v }
        }
    }
    $ids = @()
    if (-not $f['check']) { [void]$problems.Add('no Check line') }
    elseif (Test-ExcPlaceholder $f['check']) { [void]$problems.Add('Check still has the template placeholder') }
    else {
        $ids = @($f['check'].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' } | Select-Object -Unique)
        $badIds = @($ids | Where-Object { $_ -cnotmatch '^[a-z][a-z0-9-]*(\.[a-z0-9-]+)+$' })
        if ($ids.Count -eq 0) { [void]$problems.Add('Check lists no check id') }
        if ($badIds.Count -gt 0) { [void]$problems.Add("Check has ids not in check-standard's form (area.name, lower case): $($badIds -join ', ')") }
        $selfIds = @($ids | Where-Object { $_ -like 'exceptions.*' })
        if ($selfIds.Count -gt 0) { [void]$problems.Add("exceptions.* checks cannot be accepted: $($selfIds -join ', ')") }
    }
    $kind = if ($f['kind']) { $f['kind'].ToLowerInvariant() } else { '' }
    if (-not $kind) { [void]$problems.Add('no Kind line (accepted or later)') }
    elseif (@('accepted', 'later') -notcontains $kind) { [void]$problems.Add("Kind must be accepted or later (found '$($f['kind'])')") }
    $until = if ($f['until']) { $f['until'] } else { '' }
    if ($kind -eq 'later' -and ((-not $until) -or (Test-ExcPlaceholder $until))) { [void]$problems.Add('Kind is later but there is no Until line naming the event') }
    $approvedBy = ''; $approvedOn = ''; $ad = $null
    if (-not $f['approved by']) { [void]$problems.Add('no Approved by line (<name>, <YYYY-MM-DD>)') }
    else {
        $am = [regex]::Match($f['approved by'], '^(?<name>.+),\s*(?<date>\S+)$')
        if (-not $am.Success -or (Test-ExcPlaceholder $am.Groups['name'].Value)) { [void]$problems.Add("Approved by must be '<name>, <YYYY-MM-DD>' (found '$($f['approved by'])')") }
        else {
            $approvedBy = $am.Groups['name'].Value.Trim()
            $approvedOn = $am.Groups['date'].Value
            $ad = ConvertTo-IsoDate $approvedOn
            if ($null -eq $ad) { [void]$problems.Add("Approved by date is not a YYYY-MM-DD date (found '$approvedOn')") }
            elseif ($ad -gt $Today) { [void]$problems.Add("Approved by date $approvedOn is in the future") }
        }
    }
    $reviewBy = if ($f['review by']) { $f['review by'] } else { '' }
    $rd = $null
    if (-not $reviewBy) { [void]$problems.Add('no Review by line (<YYYY-MM-DD>)') }
    else {
        $rd = ConvertTo-IsoDate $reviewBy
        if ($null -eq $rd) { [void]$problems.Add("Review by is not a YYYY-MM-DD date (found '$reviewBy')") }
        elseif ($null -ne $ad -and $rd -gt $ad.AddYears(1)) {
            # Policy: an exception is looked at again at least once a year.
            [void]$problems.Add("Review by $reviewBy is more than one year after the approval date $approvedOn (the limit is one year)")
        }
    }
    $state = 'valid'; $problem = ''
    if ($problems.Count -gt 0) { $state = 'invalid'; $problem = ($problems -join '; ') }
    elseif ($rd -lt $Today) { $state = 'expired'; $problem = "review date $reviewBy has passed" }
    return [pscustomobject]@{
        file       = $Rel
        checks     = @($ids)
        kind       = $kind
        until      = $until
        approvedBy = $approvedBy
        approvedOn = $approvedOn
        reviewBy   = $reviewBy
        state      = $state
        problem    = $problem
    }
}

$excDir = Join-Path $TargetFull '.ai/decisions'
$excFiles = @()
$excDirLinked = $false
foreach ($p in @((Join-Path $TargetFull '.ai'), $excDir)) {
    if (Test-Path -LiteralPath $p -PathType Container) {
        if ((Get-Item -LiteralPath $p -Force).Attributes -band [IO.FileAttributes]::ReparsePoint) { $excDirLinked = $true }
    }
}
if ($excDirLinked) {
    if (@(Get-ChildItem -LiteralPath $excDir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'exception-*.md' }).Count -gt 0) {
        Add-Check 'exceptions.invalid' 'WARN' '.ai or .ai/decisions is a link (junction or symbolic link), so exception files are not read: make it a normal folder inside the project' '.ai/decisions'
    }
} elseif (Test-Path -LiteralPath $excDir -PathType Container) {
    $excFiles = @(Get-ChildItem -LiteralPath $excDir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -like 'exception-*.md' } | Sort-Object Name)
}
if ($excFiles.Count -gt 0) {
    $today = (Get-Date).Date
    $excById = @{}
    foreach ($ef in $excFiles) {
        $e = Read-ExceptionFile $ef ('.ai/decisions/' + $ef.Name) $today
        [void]$script:Exceptions.Add($e)
        if ($e.state -eq 'valid') { foreach ($id in $e.checks) { if (-not $excById.ContainsKey($id)) { $excById[$id] = $e } } }
    }
    $excUsed = @{}
    foreach ($r in @($script:Results)) {
        if (($r.status -eq 'FAIL' -or $r.status -eq 'WARN') -and $r.id -and $excById.ContainsKey($r.id)) {
            $e = $excById[$r.id]
            $r | Add-Member -NotePropertyName originalStatus -NotePropertyValue $r.status -Force
            $r | Add-Member -NotePropertyName exception -NotePropertyValue $e.file -Force
            $r | Add-Member -NotePropertyName kind -NotePropertyValue $e.kind -Force
            $r | Add-Member -NotePropertyName until -NotePropertyValue $e.until -Force
            $r | Add-Member -NotePropertyName reviewBy -NotePropertyValue $e.reviewBy -Force
            $r.status = 'ACCEPTED'
            $excUsed["$($e.file)|$($r.id)"] = $true
        }
    }
    foreach ($e in $script:Exceptions) {
        if ($e.state -eq 'invalid') {
            Add-Check 'exceptions.invalid' 'WARN' "Exception file is not valid, so it hides nothing: $($e.problem) (template: templates/exception.md)" $e.file
        } elseif ($e.state -eq 'expired') {
            Add-Check 'exceptions.expired' 'WARN' "Exception's review date $($e.reviewBy) has passed, so it hides nothing ($($e.checks -join ', ')): Review it with the owner and set a new date, or fix the checks" $e.file
        } else {
            foreach ($id in $e.checks) {
                if ($excUsed.ContainsKey("$($e.file)|$id")) { continue }
                if ($excById[$id].file -ne $e.file) {
                    Add-Check 'exceptions.unused' 'WARN' "Exception lists $id, which $($excById[$id].file) already accepts: list it in one file only" $e.file
                } else {
                    Add-Check 'exceptions.unused' 'WARN' "Exception lists $id, but nothing fails or warns for it: fixed (take the id out, or delete the file) or misspelled (use the id check-standard prints)" $e.file
                }
            }
        }
    }
}

$exit = 0
foreach ($r in $script:Results) { if ($r.status -eq 'FAIL') { $exit = 1 } }
Write-Report $exit
