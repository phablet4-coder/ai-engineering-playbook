# Usage: pwsh .ai/tools/security-scan.ps1 [-Path <repo>] [-Only secrets,deps,code,sql] [-OutDir <folder>] [-Native]
#
# Security scan of one repo, in Docker, with pinned scanner images. The same on Windows, macOS, Linux and in GitHub
# Actions. Run it from the repo root (or give -Path). See .ai/checklists/security.md.
#   secrets  gitleaks     the whole git history. Any finding fails.
#   deps     osv-scanner  every lockfile (composer.lock, package-lock.json, requirements.txt, poetry.lock, Cargo.lock
#                         and more). Fails on a score of 7.0 or more (high, critical) in a package that is not dev-only.
#   code     semgrep      the p/default rules. Fails on ERROR or an incomplete scan. WARNING and INFO are reported.
#   sql      this script  database code: SQL run from a string built with values (EXEC(), sp_executesql, EXECUTE ... ||),
#                         xp_cmdshell, and logins given more than they need, in .sql files; queries built by joining
#                         strings in PHP and Python. Needs no Docker. Fails on each; items to check by hand are reported.
# The scanner images are pinned by tag and digest, so a moved tag cannot change what runs.
# Findings that were checked and are not a problem go in .security-accepted.json at the repo root, each with a reason and
# a review date. An entry past its review date accepts nothing.
# What leaves the machine: osv-scanner sends package names and versions to osv.dev; semgrep downloads its rules
# (metrics off). No source code is sent. The full reports are written to -OutDir (default: a temp folder), never to the
# repo, because they describe real weaknesses.
# -Native runs the three scanners from PATH instead of in Docker, for a CI job that already runs in an image holding
# them. Their versions must be the pinned ones below. Do not use it to work around a Docker problem.
# The scan needs the whole history, so it stops on a shallow clone. Without -Native it also stops when Docker is on
# another machine, because the folders mounted into the scanners would be read there, not here.
# Exit code: 0 nothing failing, 1 findings that fail, 2 the scan could not run.
param(
    [string]$Path = '.',
    [string[]]$Only = @('secrets', 'deps', 'code', 'sql'),
    [string]$OutDir,
    [switch]$Native
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'security-common.ps1')
$Images = [ordered]@{
    secrets = 'ghcr.io/gitleaks/gitleaks:v8.30.1@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f'
    deps    = 'ghcr.io/google/osv-scanner:v2.7.1@sha256:a70ffffc2bfd33482953e5d6b64c6fcdb30239717a07b0f0d3ab2859ce3e4cde'
    code    = 'semgrep/semgrep:1.188.0@sha256:6b9720fe4840fd9469f9189ce61a8cfa5ff6200c786e7ef5a822c3ec58f880c8'
}
$Parts = @('secrets', 'deps', 'code', 'sql')
$HighScore = 7.0

$Only = @($Only -split ',' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
$bad = @($Only | Where-Object { $Parts -notcontains $_ })
if ($bad.Count) { Write-Output "Unknown scan: $($bad -join ', '). Use secrets, deps, code, sql."; exit 2 }
if (-not (Test-Path -LiteralPath $Path -PathType Container)) { Write-Output "No such folder: $Path"; exit 2 }
$Repo = (Resolve-Path -LiteralPath $Path).Path
$Binaries = @{ secrets = @('gitleaks', 'version'); deps = @('osv-scanner', '--version'); code = @('semgrep', '--version') }
$Scanners = @($Only | Where-Object { $Images.Contains($_) })
if ($Native) {
    foreach ($s in $Scanners) {
        $exe, $flag = $Binaries[$s]
        if (-not (Get-Command $exe -CommandType Application -ErrorAction SilentlyContinue)) { Write-Output "-Native: $exe is not on PATH."; exit 2 }
        $want = ((($Images[$s] -split '@')[0]) -split ':v?')[-1]
        $have = (& $exe $flag 2>&1 | Out-String).Trim()
        if ($have -notmatch "(?<![\d.])$([regex]::Escape($want))(?![\d.])") { Write-Output "-Native: $exe must be version $want, found: $have"; exit 2 }
    }
} elseif ($Scanners.Count) {
    $null = & docker info --format '{{.ServerVersion}}' 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Output 'Docker is not running. Start Docker Desktop and run the scan again.'; exit 2 }
    $endpoint = if ($env:DOCKER_HOST) { $env:DOCKER_HOST } else { [string](& docker context inspect --format '{{.Endpoints.docker.Host}}' 2>$null) }
    if ($endpoint -and $endpoint -notmatch '^(npipe|unix)://|^tcp://(localhost|127\.0\.0\.1)(:|/|$)') {
        Write-Output "Docker is on another machine ($endpoint), so the scanners would not see this folder. Run: docker context use default (or unset DOCKER_HOST)."
        exit 2
    }
}
$top = & git -C $Repo rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -ne 0 -or -not $top) { Write-Output "$Repo is not inside a git repository. The scan needs git to know which files belong to the project."; exit 2 }
$Repo = (Resolve-Path -LiteralPath $top).Path
if ((& git -C $Repo rev-parse --is-shallow-repository 2>$null) -eq 'true') {
    Write-Output "$Repo is a shallow clone, so the history cannot be scanned. Run: git fetch --unshallow (in CI, clone with full depth)."
    exit 2
}

# The scanners never see the repo folder itself. A worktree's .git is a pointer to a host path the container cannot
# follow, and build output (node_modules, .next, out) is not project code. So:
#   files    the files git tracks plus new files not ignored, as they are now in the working tree (deps, code)
#   history  a bare clone holding every branch's commits (secrets)
$Work = Join-Path ([IO.Path]::GetTempPath()) ('security-scan-src-' + [guid]::NewGuid().ToString('N'))
$Snapshot = Join-Path $Work 'files'
$History = Join-Path $Work 'history.git'
[void][IO.Directory]::CreateDirectory($Snapshot)
if (-not $OutDir) { $OutDir = Join-Path ([IO.Path]::GetTempPath()) ('security-scan-' + (Split-Path $Repo -Leaf) + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
[void][IO.Directory]::CreateDirectory($OutDir)

$err = Read-SecurityAccepted $Repo
if ($err) { Write-Output $err; exit 2 }

# Runs a scanner image with a source folder mounted read-only at /src. Returns stdout; stderr goes to a log in OutDir.
# $ScanArgs is the scanner's command line with {src} where the folder to scan goes. Docker mounts it at /src.
function Invoke-Scanner([string]$Name, [string]$Scan, [string]$Source, [string[]]$ScanArgs) {
    $log = Join-Path $OutDir "$Name.log"
    if ($Native) {
        $exe = $Binaries[$Scan][0]
        $line = @($ScanArgs | ForEach-Object { $_.Replace('{src}', $Source) })
        Push-Location -LiteralPath $Source
        try { $out = & $exe @line 2> $log } finally { Pop-Location }
    } else {
        $line = @($ScanArgs | ForEach-Object { $_.Replace('{src}', '/src') })
        # The semgrep image has no entrypoint, so its program name is given; the other two images start their scanner.
        if ($Scan -eq 'code') { $line = @($Binaries[$Scan][0]) + $line }
        $all = @('run', '--rm', '-v', "${Source}:/src:ro", '-w', '/src',
            # The mounted repo belongs to another user inside the container; let git read it.
            '-e', 'GIT_CONFIG_COUNT=1', '-e', 'GIT_CONFIG_KEY_0=safe.directory', '-e', 'GIT_CONFIG_VALUE_0=*', $Images[$Scan]) + $line
        $out = & docker @all 2> $log
    }
    return @{ Out = ($out -join "`n"); Code = $LASTEXITCODE; Log = $log }
}

# --- The sql part's rules --------------------------------------------------------------------------------------------
# Database code that runs a string as SQL is only safe when the string is built from fixed text and QUOTENAME(), and
# every value goes in as a parameter. "Stored procedures only" does not cover a procedure that builds such a string.
$SqlSkipDirs = '(^|/)(vendor|node_modules|dist|build|\.venv|venv)/'
$SqlFail = @(
    @{ Id = 'exec-dynamic'; Re = '\bEXEC(?:UTE)?\s*\('; Why = 'EXEC() runs a string as SQL with no parameters. Use sp_executesql with parameters' }
    @{ Id = 'dynamic-sql-concat'; Re = '\bsp_executesql\s+(?:@\w+\s*=\s*)?(?:N?''(?:[^'']|'''')*''|@\w+)\s*\+'; Why = 'the statement passed to sp_executesql is joined from parts in the call. Build it from fixed text, pass values as parameters' }
    @{ Id = 'dynamic-sql-concat'; Re = '\bEXECUTE\b[^;]*\|\|'; Why = 'EXECUTE runs a string joined with ||. Use format() with %I and %L, or EXECUTE ... USING' }
    @{ Id = 'dynamic-sql-concat'; Re = '\bEXECUTE\s+format\s*\([^;]*%s'; Why = 'format() with %s puts a value in the SQL text as is. Use %I for names and %L for values, or USING' }
    @{ Id = 'xp-cmdshell'; Re = '\bxp_cmdshell\b'; Why = 'xp_cmdshell runs operating system commands from the database' }
    @{ Id = 'grant-high-privilege'; Re = '\bALTER\s+ROLE\s+\[?(?:db_owner|db_ddladmin|db_securityadmin|db_accessadmin)\]?\s+ADD\s+MEMBER|\bsp_addrolemember\s+(?:@rolename\s*=\s*)?N?''(?:db_owner|db_ddladmin|db_securityadmin|db_accessadmin)''|\bALTER\s+SERVER\s+ROLE\s+\[?sysadmin|\bsp_addsrvrolemember\b|\bGRANT\s+(?:ALL\b|CONTROL\b|IMPERSONATE\b|ALTER\s+ANY\b|TAKE\s+OWNERSHIP\b)|\bSUPERUSER\b'; Why = 'a login or role gets owner or admin rights. An app login needs only what it runs' }
)
$SqlReview = @(
    @{ Id = 'sp_executesql'; Re = '\bsp_executesql\b'; Why = 'check the statement is built only from fixed text and QUOTENAME(), and every value is a parameter' }
    @{ Id = 'prepare-from'; Re = '\bPREPARE\s+\w+\s+FROM\b'; Why = 'check the prepared statement is built only from fixed text, and values go in with EXECUTE ... USING' }
    @{ Id = 'grant-table'; Re = '\bGRANT\s+(?:SELECT|INSERT|UPDATE|DELETE)\b[\w\s,\[\]\.]*\bON\b|\b(?:db_datareader|db_datawriter)\b'; Why = 'the login reads or writes tables directly. Where the standard is stored procedures only, grant EXECUTE only' }
)
$SqlCallPhp = '(?:\b(?:sqlsrv_query|sqlsrv_prepare|odbc_exec|odbc_prepare|mysqli_query|pg_query)|->(?:query|prepare|exec))\s*\('
$SqlJoinPhp = '"\s*\.\s*\$|\$[\w\[\]''"\->]+\s*\.\s*["'']|''\s*\.\s*\$|"[^"]*(?:\{\$|\$\w)'
$SqlWords = '(?i)\b(?:select|insert|update|delete|exec|execute|call|from|where)\b'
$SqlCallPy = '\.execute(?:many)?\s*\(\s*(?:[rbu]?f["'']|["''][^"'']*["'']\s*(?:%|\+|\.format\b))'

# Blanks out comments, keeping string literals and line numbers as they are.
function Remove-SqlComments([string]$Text) {
    return [regex]::Replace($Text, '/\*[\s\S]*?\*/|--[^\r\n]*|''(?:[^'']|'''')*''', {
        param($m)
        if ($m.Value.StartsWith("'")) { return $m.Value }
        return [regex]::Replace($m.Value, '[^\r\n]', ' ')
    })
}

# A line that builds dynamic SQL by joining a variable into text. The variable being built (SET @sql = @sql + N'...')
# and parameters named inside the text (N'... = @id') are fine; so are QUOTENAME() and casts to a number or date.
function Test-SqlJoin([string]$Line) {
    if ($Line -notmatch "'") { return $false }
    $acc = if ($Line -match '(?i)^\s*(?:SET|SELECT|DECLARE)\s+@(\w+)') { $Matches[1] } else { '' }
    $l = [regex]::Replace($Line, '(?i)\bQUOTENAME\s*\([^)]*\)', 'q')
    $l = [regex]::Replace($l, '(?i)\b(?:TRY_)?(?:CAST|CONVERT)\s*\([^)]*\b(?:INT|BIGINT|SMALLINT|TINYINT|BIT|DECIMAL|NUMERIC|DATE|DATETIME2?|UNIQUEIDENTIFIER)\b[^)]*\)', 'n')
    $l = [regex]::Replace($l, "N?'(?:[^']|'')*'", "''")
    foreach ($m in [regex]::Matches($l, '(?<!@)(?:\+\s*@(\w+)|@(\w+)\s*\+)')) {
        $name = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[2].Value }
        if ($name -ne $acc) { return $true }
    }
    return $false
}

# Returns one object per finding (Kind FAIL or REVIEW), plus one with Kind 'files' giving how many files were read.
function Get-SqlFindings([string]$Root) {
    $out = New-Object System.Collections.Generic.List[object]
    $count = 0
    foreach ($file in (Get-ChildItem -LiteralPath $Root -Recurse -File -Include '*.sql', '*.php', '*.py' -ErrorAction SilentlyContinue)) {
        $rel = $file.FullName.Substring($Root.Length).TrimStart('\', '/').Replace('\', '/')
        if ($rel -match $SqlSkipDirs) { continue }
        $count++
        $text = [IO.File]::ReadAllText($file.FullName)
        $ext = $file.Extension.ToLowerInvariant()
        if ($ext -eq '.sql') { $text = Remove-SqlComments $text }
        $lines = $text -split '\r?\n'
        $dynamic = $ext -eq '.sql' -and $text -match '(?i)\bsp_executesql\b|\bEXEC(?:UTE)?\s*\(|\bEXECUTE\s+(?:format\b|N?)|\bPREPARE\b'
        for ($n = 0; $n -lt $lines.Count; $n++) {
            $line = $lines[$n]
            $hit = $null
            if ($ext -eq '.sql') {
                foreach ($r in $SqlFail) { if ($line -match "(?i)$($r.Re)") { $hit = @{ Kind = 'FAIL'; Id = $r.Id; Why = $r.Why }; break } }
                if (-not $hit -and $dynamic -and (Test-SqlJoin $line)) { $hit = @{ Kind = 'FAIL'; Id = 'dynamic-sql-concat'; Why = 'a variable is joined into SQL text that is then run. Pass it as a parameter, or QUOTENAME() it if it is a name' } }
                if (-not $hit) { foreach ($r in $SqlReview) { if ($line -match "(?i)$($r.Re)") { $hit = @{ Kind = 'REVIEW'; Id = $r.Id; Why = $r.Why }; break } } }
            } elseif ($ext -eq '.php') {
                if ($line -match '^\s*(?://|#|\*)') { continue }
                if ($line -match "(?i)$SqlCallPhp" -and $line -match $SqlWords -and $line -match $SqlJoinPhp) { $hit = @{ Kind = 'FAIL'; Id = 'sql-concat-php'; Why = 'a query is built by joining a variable into the SQL text. Use ? placeholders and pass the values' } }
            } else {
                if ($line -match '^\s*#') { continue }
                if ($line -match $SqlCallPy) { $hit = @{ Kind = 'FAIL'; Id = 'sql-concat-py'; Why = 'a query is built with an f-string, %, + or format(). Use placeholders and pass the values' } }
            }
            if ($hit) { $out.Add([pscustomobject]@{ Kind = $hit.Kind; Id = $hit.Id; File = $rel; Line = $n + 1; Why = $hit.Why }) }
        }
    }
    $out.Add([pscustomobject]@{ Kind = 'files'; Count = $count })
    return $out
}

$Rows = New-Object System.Collections.Generic.List[object]
$Failed = $false
$Broken = $false

Write-Output "Security scan of $Repo"
try {

if ($Only -contains 'deps' -or $Only -contains 'code' -or $Only -contains 'sql') {
    $list = (& git -C $Repo ls-files -z --cached --others --exclude-standard) -join "`n"
    if ($LASTEXITCODE -ne 0) { Write-Output 'git ls-files failed: cannot list the project files.'; exit 2 }
    foreach ($rel in ($list -split "`0")) {
        if (-not $rel) { continue }
        $src = Join-Path $Repo $rel
        if (-not (Test-Path -LiteralPath $src -PathType Leaf)) { continue }   # deleted in the working tree, or a submodule
        $dst = Join-Path $Snapshot $rel
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $dst))
        [IO.File]::Copy($src, $dst, $true)
    }
}

# --- secrets: gitleaks ---------------------------------------------------------------------------------------------
if ($Only -contains 'secrets') {
    $null = & git clone -q --bare $Repo $History 2>&1
    if ($LASTEXITCODE -ne 0) { $Rows.Add(@('secrets', 'ERROR', 'could not copy the git history for gitleaks (git clone --bare failed)')); $Broken = $true }
    else {
    $r = Invoke-Scanner 'gitleaks' 'secrets' $History @('git', '{src}', '--redact', '--no-banner', '--exit-code', '0',
        '--report-format', 'json', '--report-path', '-', '--log-level', 'info')
    # A run that saw no commits found nothing because it looked at nothing: that is a failure, never a pass.
    $commits = 0
    $m = Select-String -LiteralPath $r.Log -Pattern '(\d+) commits scanned' | Select-Object -Last 1
    if ($m) { $commits = [int]$m.Matches[0].Groups[1].Value }
    if ($r.Code -ne 0 -or -not $r.Out.Trim().StartsWith('[')) { $Rows.Add(@('secrets', 'ERROR', "gitleaks did not run (exit $($r.Code)). See $($r.Log)")); $Broken = $true }
    elseif ($commits -lt 1) { $Rows.Add(@('secrets', 'ERROR', "gitleaks scanned no commits, so it checked nothing. See $($r.Log)")); $Broken = $true }
    else {
        [IO.File]::WriteAllText((Join-Path $OutDir 'gitleaks.json'), $r.Out)
        $fail = @(); $acc = 0
        foreach ($f in @($r.Out | ConvertFrom-Json)) {
            if (Find-Accepted 'gitleaks' @($f.RuleID) $f.File '') { $acc++; continue }
            $fail += "    $($f.RuleID)  $($f.File):$($f.StartLine)  commit $($f.Commit.Substring(0, 7))"
        }
        $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
        $Rows.Add(@('secrets', $status, "$($fail.Count) secret(s) in $commits commits of git history, $acc accepted")); foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
        if ($fail.Count) { $Failed = $true }
    }
    }
}

# --- deps: osv-scanner ---------------------------------------------------------------------------------------------
if ($Only -contains 'deps') {
    $r = Invoke-Scanner 'osv-scanner' 'deps' $Snapshot @('scan', 'source', '-r', '{src}', '--format', 'json')
    # osv-scanner exits 1 when it finds vulnerabilities and 128 when there is no lockfile; anything else is an error.
    if ($r.Code -eq 128) { $Rows.Add(@('deps', 'ok', 'no lockfile found')) }
    elseif (($r.Code -ne 0 -and $r.Code -ne 1) -or -not $r.Out.Trim().StartsWith('{')) { $Rows.Add(@('deps', 'ERROR', "osv-scanner did not run (exit $($r.Code)). See $($r.Log)")); $Broken = $true }
    else {
        [IO.File]::WriteAllText((Join-Path $OutDir 'osv-scanner.json'), $r.Out)
        $fail = @(); $report = @(); $acc = 0
        foreach ($res in @(($r.Out | ConvertFrom-Json).results)) {
            $lock = ([string]$res.source.path).Replace('\', '/') -replace '^(/src|.*/security-scan-src-[0-9a-f]{32}/files)/', ''
            foreach ($p in @($res.packages)) {
                $name = $p.package.name; $dev = @($p.dependency_groups) -contains 'dev'
                foreach ($g in @($p.groups)) {
                    $ids = @($g.ids) + @($g.aliases)
                    if (Find-Accepted 'osv' $ids $lock $name) { $acc++; continue }
                    $score = 0.0; $scored = [double]::TryParse([string]$g.max_severity, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$score)
                    $line = "    {0}  {1} {2}{3}  score {4}  {5}" -f $g.ids[0], $name, $p.package.version, $(if ($dev) { ' (dev)' } else { '' }), $(if ($scored) { $score } else { 'none' }), $lock
                    if ($scored -and $score -ge $HighScore -and -not $dev) { $fail += $line } else { $report += $line }
                }
            }
        }
        $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
        $Rows.Add(@('deps', $status, "$($fail.Count) high or critical, $($report.Count) lower or dev-only (reported), $acc accepted"))
        foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
        if ($report.Count) { $Rows.Add(@('', '', '  reported, not failing:')); foreach ($l in $report) { $Rows.Add(@('', '', $l)) } }
        if ($fail.Count) { $Failed = $true }
    }
}

# --- code: semgrep -------------------------------------------------------------------------------------------------
if ($Only -contains 'code') {
    $r = Invoke-Scanner 'semgrep' 'code' $Snapshot @('scan', '--config', 'p/default', '--metrics=off',
        '--json', '--quiet', '--exclude', 'vendor', '--exclude', 'node_modules', '--exclude', 'dist', '--exclude', 'build')
    if ($r.Code -ne 0 -or -not $r.Out.Trim().StartsWith('{')) { $Rows.Add(@('code', 'ERROR', "semgrep did not run (exit $($r.Code)). See $($r.Log)")); $Broken = $true }
    else {
        [IO.File]::WriteAllText((Join-Path $OutDir 'semgrep.json'), $r.Out)
        $j = $r.Out | ConvertFrom-Json
        $fail = @(); $report = @(); $acc = 0
        foreach ($f in @($j.results)) {
            if (Find-Accepted 'semgrep' @($f.check_id) $f.path '') { $acc++; continue }
            $short = $f.check_id -replace '^.*\.', ''
            $line = "    {0}  {1}  {2}:{3}" -f $f.extra.severity, $short, $f.path, $f.start.line
            if ($f.extra.severity -eq 'ERROR') { $fail += $line } else { $report += $line }
        }
        $errors = @($j.errors | Where-Object { $null -ne $_ })
        if ($errors.Count -gt 0) {
            $status = 'ERROR'
            $note = ", $($errors.Count) scanner error(s); scan incomplete (see $($r.Log) and semgrep.json)"
            $Broken = $true
        } else {
            $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
            $note = ''
        }
        $Rows.Add(@('code', $status, "$($fail.Count) ERROR, $($report.Count) WARNING or INFO (reported), $acc accepted$note"))
        foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
        if ($report.Count) { $Rows.Add(@('', '', '  reported, not failing:')); foreach ($l in $report) { $Rows.Add(@('', '', $l)) } }
        if ($fail.Count) { $Failed = $true }
    }
}

# --- sql: database code, checked by this script ----------------------------------------------------------------
if ($Only -contains 'sql') {
    $fail = @(); $report = @(); $acc = 0; $files = 0
    foreach ($f in (Get-SqlFindings $Snapshot)) {
        if ($f.Kind -eq 'files') { $files = $f.Count; continue }
        if (Find-Accepted 'sql' @($f.Id) $f.File '') { $acc++; continue }
        $line = "    {0}  {1}:{2}  {3}" -f $f.Id, $f.File, $f.Line, $f.Why
        if ($f.Kind -eq 'FAIL') { $fail += $line } else { $report += $line }
    }
    if ($files -eq 0) { $Rows.Add(@('sql', 'ok', 'no .sql, .php or .py files')) }
    else {
        $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
        $Rows.Add(@('sql', $status, "$($fail.Count) failing, $($report.Count) to check by hand (reported), $acc accepted, in $files file(s)"))
        foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
        if ($report.Count) { $Rows.Add(@('', '', '  reported, not failing:')); foreach ($l in $report) { $Rows.Add(@('', '', $l)) } }
        if ($fail.Count) { $Failed = $true }
    }
}

} finally {
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
}

$toolOf = @{ secrets = 'gitleaks'; deps = 'osv'; code = 'semgrep'; sql = 'sql' }
Add-UnusedAcceptedWarnings @($Only | ForEach-Object { $toolOf[$_] })
Write-SecurityRows $Rows
Write-Output "Full reports (keep private, never commit): $OutDir"

if ($Broken) { exit 2 }
if ($Failed) { exit 1 }
exit 0
