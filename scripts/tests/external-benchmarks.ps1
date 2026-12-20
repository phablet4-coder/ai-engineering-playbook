#requires -Version 7.2
$ErrorActionPreference='Stop'
$s=Split-Path $PSScriptRoot
$temp=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
New-Item -Type Directory $temp | Out-Null
try {
    $file=Join-Path $temp 'fit.json'
    $doc=@{system=@{total_ram_gb=32;gpu_vram_gb=32;unified_memory=$true;has_gpu=$true;cpu_cores=8};models=@()}
    $doc|ConvertTo-Json|Set-Content $file
    $plan=& "$s/get-llmfit-plan.ps1" -InputFile $file
    if($plan.Hardware.VramGiB -ne 0){throw 'Shared memory counted twice'}
    $doc.system.unified_memory=$false
    $doc.system.gpu_vram_gb=8
    $doc|ConvertTo-Json|Set-Content $file
    $plan=& "$s/get-llmfit-plan.ps1" -InputFile $file
    if($plan.Hardware.VramGiB -ne 8){throw 'Dedicated GPU not imported'}
    foreach($path in 'benchmark','tmp.benchmarks/polyglot-benchmark'){
        New-Item -Type Directory "$temp/$path" | Out-Null
    }
    Set-Content "$temp/benchmark/Dockerfile" 'FROM scratch'
    Set-Content "$temp/benchmark/benchmark.py" '# fixture'
    function git { '0123456789abcdef'; $global:LASTEXITCODE=0 }
    function docker { throw 'Preview must not call Docker' }
    $preview=& "$s/run-aider-benchmark.ps1" -AiderPath $temp -Model coder-3 -Keywords 'python/exercises/practice/bowling' -WhatIf
    if($preview.Arguments -notcontains '--threads' -or $preview.Arguments -notcontains 'lm_studio/coder-3' -or
        $preview.Arguments -contains '/var/run/docker.sock' -or $preview.Arguments -contains '--privileged'){
        throw 'Unexpected container plan'
    }
    if ($preview.Arguments -notcontains '-u' -or $preview.Arguments -notcontains '--keywords') {
        throw 'Missing live output or exercise filter'
    }
    $stats=& "$s/run-aider-benchmark.ps1" -AiderPath $temp -Model coder-3 -Stats example-run -WhatIf
    if($stats.Arguments -notcontains '/benchmarks/example-run'){throw 'Stats path'}
    $calls = [Collections.Generic.List[object]]::new()
    function docker {
        $calls.Add(@($args))
        if ($args[0] -eq 'build') {
            $recipe = Get-Content -LiteralPath $args[2] -Raw
            if ($recipe -notmatch 'RUN sed -i' -or $recipe.Contains("`r")) {
                throw 'Shell-script normalization missing'
            }
        }
        $global:LASTEXITCODE=0
    }
    & "$s/run-aider-benchmark.ps1" -AiderPath $temp -Model coder-3 -Build
    if ($calls.Count -ne 2 -or $calls[0][0] -ne 'build' -or $calls[1][0] -ne 'run') {
        throw 'Build and run order'
    }
} finally {
    # Only this generated test directory is removed.
    Remove-Item -LiteralPath $temp -Recurse -Force
}
'External benchmark integration tests passed.'
