#requires -Version 7.2
[CmdletBinding()]
param(
    [object]$Hardware, [object[]]$Inventory,
    [ValidateSet('Code','Summarize','Fixtures','Handoff')][string]$Task = 'Code',
    [ValidateRange(1,16)][int]$MinimumB = 1,
    [ValidateRange(1,16)][int]$PreferredB = 16,
    [ValidateRange(512,16384)][int]$ContextBudget = 16384,
    [ValidateSet("Low","Sensitive")][string]$Risk = "Low",
    [string]$Report
)
$ErrorActionPreference = 'Stop'
if ($Risk -ne 'Low') { throw 'Route sensitive work to the independent reviewers.' }
if (!$Hardware) { $Hardware = & "$PSScriptRoot/detect-hardware.ps1" }
if (!$PSBoundParameters.ContainsKey('Inventory')) {
    $raw = lms ls --json
    if ($LASTEXITCODE) { throw 'Cannot list LM Studio models.' }
    $Inventory = $raw | ConvertFrom-Json
}
$profiles = Get-Content "$PSScriptRoot/../profiles/local.json" -Raw | ConvertFrom-Json
$profile = $profiles | Where-Object {
    $_.minVram -le $Hardware.VramGiB -and $_.minRam -le [math]::Round([double]$Hardware.RamGiB)
} | Select-Object -Last 1
if (!$profile) { throw 'No profile fits this machine.' }
$context = [math]::Min([int]$profile.context,$ContextBudget)
$records = @()
if ($Report) {
    $records = Get-Content -LiteralPath $Report -Raw | ConvertFrom-Json
    if (!$records -or @($records | Where-Object {
        $_.suite -ne 'local-v1' -or $_.total -ne 30 -or $_.errors -ne 0 -or
        $_.cases.Count -ne 30 -or $_.seconds -le 0 -or
        $_.passed -ne @($_.cases | Where-Object passed).Count
    }).Count) {
        throw 'Use complete local-v1 runs without transport errors.'
    }
}
$candidates = foreach ($item in $Inventory) {
    $key = $item.modelKey
    if ($item.type -ne 'llm' -or $key -notmatch '^[a-z0-9][a-z0-9._/-]*$') { continue }
    if ($item.paramsString -notmatch '^(\d+(?:\.\d+)?)B$') { continue }
    $b = [double]$Matches[1]
    if ($b -lt $MinimumB -or $b -gt $profile.maxB -or $item.maxContextLength -lt $context) { continue }
    $size = $item.sizeBytes / 1GB
    $gpuBudget = [math]::Max(0.0, [double]$Hardware.VramGiB - 1.5)
    if ($size -le 0 -or $size -gt ($Hardware.RamGiB * 0.5 + $gpuBudget)) { continue }
    $run = $records | Where-Object { $_.model -ceq $key } | Select-Object -Last 1
    if ($Report -and (!$run -or $run.passed -le 0)) { continue }
    [pscustomobject]@{
        Profile = $profile.name
        Model = $key
        Context = $context
        EstimatedCpuWeightsGiB = [math]::Round([math]::Max(0.0,$size - $gpuBudget),2)
        Passed = $run.passed
        Seconds = $run.seconds
        Coder = ($Task -eq 'Code' -and $key -match 'coder|code-')
        Distance = [math]::Abs($b - $(if ($Task -eq 'Code') { $PreferredB } else { 3 }))
    }
}
if (!$candidates) { throw 'No eligible installed model. Check inventory, limits and report.' }
$candidates | Sort-Object @{Expression='Passed';Descending=$true}, Seconds,
    @{Expression='Coder';Descending=$true}, Distance, Model | Select-Object -First 1
