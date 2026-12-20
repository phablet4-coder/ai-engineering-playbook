#requires -Version 7.2
[CmdletBinding()]
param([string]$InputFile, [ValidateRange(1,50)][int]$Limit = 10)
$ErrorActionPreference = 'Stop'
if ($InputFile) {
    $data = Get-Content -LiteralPath $InputFile -Raw | ConvertFrom-Json
    $version = 'imported'
} else {
    $version = (& llmfit --version | Out-String).Trim()
    if ($LASTEXITCODE) { throw 'llmfit version check failed.' }
    $raw = & llmfit recommend --json --use-case coding --limit $Limit
    if ($LASTEXITCODE) { throw 'llmfit recommend failed.' }
    $data = $raw | ConvertFrom-Json
}
if (!$data.system -or $null -eq $data.models -or $data.system.total_ram_gb -le 0) {
    throw 'Expected an llmfit recommend JSON document.'
}
# Shared memory must not become dedicated VRAM in the profile selector.
$vram = 0
if (!$data.system.unified_memory -and $data.system.has_gpu) {
    $vram = [double]$data.system.gpu_vram_gb
}
if ($vram -lt 0) { throw 'Invalid GPU memory.' }
[pscustomobject]@{
    Version = $version
    Hardware = [pscustomobject]@{
        RamGiB = [double]$data.system.total_ram_gb
        VramGiB = $vram
        VramSource = 'llmfit'
        LogicalProcessors = $data.system.cpu_cores
    }
    Recommendations = @($data.models | Where-Object { $_.params_b -gt 0 -and $_.params_b -le 16 } |
        Select-Object -First $Limit name,params_b,best_quant,usable_context,estimated_tps,estimate_confidence,fit_level)
}
