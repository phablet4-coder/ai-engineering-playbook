#requires -Version 7.2
$ErrorActionPreference = 'Stop'
$s = Split-Path $PSScriptRoot
function Assert-Result($Condition, $Label) {
    if (!$Condition) { throw "Failed: $Label" }
}
function Assert-Rejected([scriptblock]$Action) {
    try { & $Action } catch { return }
    throw 'Expected rejection'
}
$items = foreach ($n in 3,7,14,16) {
    [pscustomobject]@{type='llm';modelKey="coder-$n";paramsString="$($n)B";sizeBytes=$n * 600MB;maxContextLength=32768}
}
foreach ($pair in @(@(0,3),@(4,7),@(6,14),@(8,14),@(12,16))) {
    $hw = & "$s/detect-hardware.ps1" -VramGiB $pair[0] -RamGiB 32
    $choice = & "$s/select-local-model.ps1" -Hardware $hw -Inventory $items
    Assert-Result ($choice.Model -eq "coder-$($pair[1])") "VRAM $($pair[0])"
}
$hw = & "$s/detect-hardware.ps1" -VramGiB 6 -RamGiB 16
$p = @{Hardware=$hw;Inventory=$items}
Assert-Result ((& "$s/select-local-model.ps1" @p).Model -eq 'coder-7') 'RAM limit'
Assert-Result ((& "$s/select-local-model.ps1" @p -Task Handoff).Model -eq 'coder-3') 'handoff'
Assert-Rejected { & "$s/select-local-model.ps1" @p -Risk Sensitive }
Assert-Rejected { & "$s/select-local-model.ps1" @p -MinimumB 14 }
Assert-Rejected { & "$s/select-local-model.ps1" -Hardware $hw -Inventory @() }
$file = [IO.Path]::GetTempFileName()
try {
    Copy-Item "$s/../templates/aider.conf.yml" $file -Force
    $old = Get-Content $file -Raw
    & "$s/configure-aider.ps1" -Model coder-3 -Path $file -WhatIf
    Assert-Result ((Get-Content $file -Raw) -ceq $old) 'preview'
    & "$s/configure-aider.ps1" -Model coder-3 -Path $file
    Assert-Result ((Get-Content $file -Raw) -ceq $old.Replace('qwen/qwen2.5-coder-14b','coder-3')) 'config'
    Assert-Rejected { & "$s/configure-aider.ps1" -Model "x\ny" -Path $file }
    $answers = Get-Content "$s/../benchmarks/local-v1.json" -Raw | ConvertFrom-Json
    $state = @{index=-1}
    function Invoke-RestMethod {
        $state.index++
        $reply = if ($state.index -eq 0) { 'wrong' } else { $answers[$state.index-1].answer }
        @{choices=@(@{message=@{content=$reply}});usage=@{completion_tokens=1}}
    }
    $run = & "$s/benchmark-model.ps1" -Model coder-3
    Assert-Result ($run.firstPass -eq 29 -and $run.passed -eq 30 -and $run.completionTokens -eq 31) 'retry scoring'
    $run | ConvertTo-Json -Depth 5 | Set-Content $file
    Assert-Result ((& "$s/select-local-model.ps1" @p -Report $file).Model -eq 'coder-3') 'report'
    $run.total = 2
    $run | ConvertTo-Json -Depth 5 | Set-Content $file
    Assert-Rejected { & "$s/select-local-model.ps1" @p -Report $file }
    $work = & "$s/measure-local-work.ps1" -Path "$s/../benchmarks/outcomes.example.csv"
    Assert-Result ($work.AcceptedPerHour -eq 6) 'review and rejected time'
} finally {
    Remove-Item -LiteralPath $file
}
'Local model checks passed.'
