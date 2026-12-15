# Shared by security-scan.ps1 and security-probe.ps1 (dot-sourced). Reads .security-accepted.json and matches findings
# against it. See .ai/checklists/security.md, "Accepting a finding".

# Loads the accepted entries of one repo into $script:Accepted, and any problems with the file into $script:Problems.
# Returns an error message if the file cannot be read at all, otherwise $null.
function Read-SecurityAccepted([string]$Repo) {
    $script:Accepted = @()
    $script:Problems = New-Object System.Collections.Generic.List[string]
    if (-not $Repo) { return $null }
    $file = Join-Path $Repo '.security-accepted.json'
    if (-not (Test-Path -LiteralPath $file)) { return $null }
    try { $raw = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json } catch { return ".security-accepted.json is not valid JSON: $($_.Exception.Message)" }
    $today = (Get-Date).Date
    $i = 0
    foreach ($e in @($raw.accepted)) {
        $i++
        $missing = @('tool', 'id', 'reason', 'approvedBy', 'approvedOn', 'reviewBy' | Where-Object { -not $e.$_ })
        $review = [datetime]::MinValue
        if ($missing.Count) { $script:Problems.Add("entry $i ($($e.id)) is missing $($missing -join ', '): it accepts nothing"); continue }
        if (-not [datetime]::TryParseExact([string]$e.reviewBy, 'yyyy-MM-dd', $null, 'None', [ref]$review)) { $script:Problems.Add("entry $i ($($e.id)): reviewBy '$($e.reviewBy)' is not yyyy-MM-dd: it accepts nothing"); continue }
        if ($review -lt $today) { $script:Problems.Add("entry $i ($($e.id)) passed its review date $($e.reviewBy): it accepts nothing until it is checked again"); continue }
        $script:Accepted += [pscustomobject]@{ Tool = [string]$e.tool; Id = [string]$e.id; File = [string]$e.file; Package = [string]$e.package; Used = $false; N = $i }
    }
    return $null
}

# Returns the accepted entry that covers a finding, or $null. An entry's file and package, when given, must match too.
function Find-Accepted([string]$Tool, [string[]]$Ids, [string]$File, [string]$Package) {
    foreach ($a in $script:Accepted) {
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

# Adds a warning for each entry of the given tools that matched nothing in this run.
function Add-UnusedAcceptedWarnings([string[]]$Tools) {
    foreach ($a in $script:Accepted) {
        if (-not $a.Used -and $Tools -contains $a.Tool) { $script:Problems.Add("entry $($a.N) ($($a.Id)) matched nothing: fixed, or misspelled? Remove it") }
    }
}

# Prints the summary rows: a row with a part name is a result line; a row without one is a detail line.
function Write-SecurityRows($Rows) {
    foreach ($row in $Rows) {
        if ($row[0]) { Write-Output ("  {0,-8} {1,-5} {2}" -f $row[0], $row[1], $row[2]) } else { Write-Output $row[2] }
    }
    foreach ($p in $script:Problems) { Write-Output "  warn  .security-accepted.json $p" }
}
