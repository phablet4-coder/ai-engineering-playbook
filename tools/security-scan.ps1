# Usage: pwsh .ai/tools/security-scan.ps1 [-Path <repo>] [-Only secrets,deps,code] [-OutDir <folder>]
#
# Security scan of one repo, in Docker, with pinned scanner images. The same on Windows, macOS, Linux and in GitHub
# Actions. Run it from the repo root (or give -Path). See .ai/checklists/security.md.
#   secrets  gitleaks     the whole git history. Any finding fails.
#   deps     osv-scanner  every lockfile (composer.lock, package-lock.json, requirements.txt, poetry.lock, Cargo.lock
#                         and more). Fails on a score of 7.0 or more (high, critical) in a package that is not dev-only.
#   code     semgrep      the p/default rules. Fails on ERROR. WARNING and INFO are reported.
# Findings that were checked and are not a problem go in .security-accepted.json at the repo root, each with a reason and
# a review date. An entry past its review date accepts nothing.
# What leaves the machine: osv-scanner sends package names and versions to osv.dev; semgrep downloads its rules
# (metrics off). No source code is sent. The full reports are written to -OutDir (default: a temp folder), never to the
# repo, because they describe real weaknesses.
# Exit code: 0 nothing failing, 1 findings that fail, 2 the scan could not run.
param(
    [string]$Path = '.',
    [string[]]$Only = @('secrets', 'deps', 'code'),
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
$Images = [ordered]@{
    secrets = 'ghcr.io/gitleaks/gitleaks:v8.30.1'
    deps    = 'ghcr.io/google/osv-scanner:v2.7.1'
    code    = 'semgrep/semgrep:1.188.0'
}
$HighScore = 7.0

$Only = @($Only -split ',' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
$bad = @($Only | Where-Object { -not $Images.Contains($_) })
if ($bad.Count) { Write-Output "Unknown scan: $($bad -join ', '). Use secrets, deps, code."; exit 2 }
if (-not (Test-Path -LiteralPath $Path -PathType Container)) { Write-Output "No such folder: $Path"; exit 2 }
$Repo = (Resolve-Path -LiteralPath $Path).Path
$null = & docker info --format '{{.ServerVersion}}' 2>&1
if ($LASTEXITCODE -ne 0) { Write-Output 'Docker is not running. Start Docker Desktop and run the scan again.'; exit 2 }
$top = & git -C $Repo rev-parse --show-toplevel 2>$null
if ($LASTEXITCODE -ne 0 -or -not $top) { Write-Output "$Repo is not inside a git repository. The scan needs git to know which files belong to the project."; exit 2 }
$Repo = (Resolve-Path -LiteralPath $top).Path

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
$Today = (Get-Date).Date

# --- Accepted findings ---------------------------------------------------------------------------------------------
$Accepted = @()
$Problems = New-Object System.Collections.Generic.List[string]
$AcceptFile = Join-Path $Repo '.security-accepted.json'
if (Test-Path -LiteralPath $AcceptFile) {
    try { $raw = Get-Content -LiteralPath $AcceptFile -Raw | ConvertFrom-Json } catch { Write-Output ".security-accepted.json is not valid JSON: $($_.Exception.Message)"; exit 2 }
    $i = 0
    foreach ($e in @($raw.accepted)) {
        $i++
        $missing = @('tool', 'id', 'reason', 'approvedBy', 'approvedOn', 'reviewBy' | Where-Object { -not $e.$_ })
        $review = [datetime]::MinValue
        if ($missing.Count) { $Problems.Add("entry $i ($($e.id)) is missing $($missing -join ', '): it accepts nothing"); continue }
        if (-not [datetime]::TryParseExact([string]$e.reviewBy, 'yyyy-MM-dd', $null, 'None', [ref]$review)) { $Problems.Add("entry $i ($($e.id)): reviewBy '$($e.reviewBy)' is not yyyy-MM-dd: it accepts nothing"); continue }
        if ($review -lt $Today) { $Problems.Add("entry $i ($($e.id)) passed its review date $($e.reviewBy): it accepts nothing until it is checked again"); continue }
        $Accepted += [pscustomobject]@{ Tool = [string]$e.tool; Id = [string]$e.id; File = [string]$e.file; Package = [string]$e.package; Used = $false; N = $i }
    }
}

function Find-Accepted([string]$Tool, [string[]]$Ids, [string]$File, [string]$Package) {
    foreach ($a in $Accepted) {
        if ($a.Tool -ne $Tool) { continue }
        $idHit = $false
        foreach ($id in $Ids) { if ($id -and ($id -eq $a.Id -or $id.EndsWith('.' + $a.Id))) { $idHit = $true } }
        if (-not $idHit) { continue }
        if ($a.File -and $a.File -ne $File) { continue }
        if ($a.Package -and $a.Package -ne $Package) { continue }
        $a.Used = $true
        return $a
    }
    return $null
}

# Runs a scanner image with a source folder mounted read-only at /src. Returns stdout; stderr goes to a log in OutDir.
function Invoke-Scanner([string]$Name, [string]$Source, [string[]]$DockerArgs) {
    $log = Join-Path $OutDir "$Name.log"
    $all = @('run', '--rm', '-v', "${Source}:/src:ro",
        # The mounted repo belongs to another user inside the container; let git read it.
        '-e', 'GIT_CONFIG_COUNT=1', '-e', 'GIT_CONFIG_KEY_0=safe.directory', '-e', 'GIT_CONFIG_VALUE_0=*') + $DockerArgs
    $out = & docker @all 2> $log
    return @{ Out = ($out -join "`n"); Code = $LASTEXITCODE; Log = $log }
}

$Rows = New-Object System.Collections.Generic.List[object]
$Failed = $false
$Broken = $false

Write-Output "Security scan of $Repo"
try {

if ($Only -contains 'deps' -or $Only -contains 'code') {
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
    $r = Invoke-Scanner 'gitleaks' $History @($Images.secrets, 'git', '/src', '--redact', '--no-banner', '--exit-code', '0',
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
    $r = Invoke-Scanner 'osv-scanner' $Snapshot @($Images.deps, 'scan', 'source', '-r', '/src', '--format', 'json')
    # osv-scanner exits 1 when it finds vulnerabilities and 128 when there is no lockfile; anything else is an error.
    if ($r.Code -eq 128) { $Rows.Add(@('deps', 'ok', 'no lockfile found')) }
    elseif (($r.Code -ne 0 -and $r.Code -ne 1) -or -not $r.Out.Trim().StartsWith('{')) { $Rows.Add(@('deps', 'ERROR', "osv-scanner did not run (exit $($r.Code)). See $($r.Log)")); $Broken = $true }
    else {
        [IO.File]::WriteAllText((Join-Path $OutDir 'osv-scanner.json'), $r.Out)
        $fail = @(); $report = @(); $acc = 0
        foreach ($res in @(($r.Out | ConvertFrom-Json).results)) {
            $lock = ([string]$res.source.path) -replace '^/src/', ''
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
    $r = Invoke-Scanner 'semgrep' $Snapshot @('-w', '/src', $Images.code, 'semgrep', 'scan', '--config', 'p/default', '--metrics=off',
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
        $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
        $note = if (@($j.errors).Count) { ", $(@($j.errors).Count) file(s) semgrep could not parse" } else { '' }
        $Rows.Add(@('code', $status, "$($fail.Count) ERROR, $($report.Count) WARNING or INFO (reported), $acc accepted$note"))
        foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
        if ($report.Count) { $Rows.Add(@('', '', '  reported, not failing:')); foreach ($l in $report) { $Rows.Add(@('', '', $l)) } }
        if ($fail.Count) { $Failed = $true }
    }
}

} finally {
    Remove-Item -LiteralPath $Work -Recurse -Force -ErrorAction SilentlyContinue
}

foreach ($row in $Rows) {
    if ($row[0]) { Write-Output ("  {0,-8} {1,-5} {2}" -f $row[0], $row[1], $row[2]) } else { Write-Output $row[2] }
}
foreach ($a in $Accepted) { if (-not $a.Used -and $Only -contains @{ gitleaks = 'secrets'; osv = 'deps'; semgrep = 'code' }[$a.Tool]) { $Problems.Add("entry $($a.N) ($($a.Id)) matched nothing: fixed, or misspelled? Remove it") } }
foreach ($p in $Problems) { Write-Output "  warn  .security-accepted.json $p" }
Write-Output "Full reports (keep private, never commit): $OutDir"

if ($Broken) { exit 2 }
if ($Failed) { exit 1 }
exit 0
