#requires -Version 7.2
param([Parameter(Mandatory)][string]$Path)
$ErrorActionPreference = 'Stop'
$rows = @(Import-Csv -LiteralPath $Path)
if (!$rows.Count) { throw 'No tasks.' }
foreach ($r in $rows) {
    if (!$r.model -or !$r.task -or $r.accepted -notmatch '^[01]$' -or
        $r.workSeconds -notmatch '^[1-9]\d*$' -or $r.reviewSeconds -notmatch '^\d+$' -or
        $r.reworkSeconds -notmatch '^\d+$') { throw 'Invalid task row.' }
}
foreach ($group in $rows | Group-Object model) {
    $seconds = 0.0
    $accepted = 0
    $seen = @{}
    foreach ($r in $group.Group) {
        if ($seen.ContainsKey($r.task)) { throw 'Duplicate task for one model.' }
        $seen[$r.task] = $true
        $seconds += [double]$r.workSeconds + [double]$r.reviewSeconds + [double]$r.reworkSeconds
        $accepted += [int]$r.accepted
    }
    [pscustomobject]@{
        Model=$group.Name; Tasks=$group.Count; Accepted=$accepted; Seconds=$seconds
        AcceptedPerHour=[math]::Round(3600 * $accepted / $seconds,2)
    }
}
