#requires -Version 7.2
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$AiderPath,
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._/-]*$')][string]$Model,
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9_-]*$')][string]$Run = 'local-smoke',
    [ValidateRange(1,225)][int]$NumTests = 3,
    [ValidateRange(1,65535)][int]$Port = 1234,
    [ValidateSet('whole','diff')][string]$EditFormat = 'whole',
    [ValidateRange(2,32)][int]$MemoryGiB = 8,
    [ValidatePattern('^[a-zA-Z0-9,/_-]+$')][string]$Keywords,
    [switch]$Build,
    [string]$Stats
)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath $AiderPath).Path
if ($root.Contains(',')) { throw 'Docker bind paths cannot contain a comma.' }
foreach ($required in 'benchmark/Dockerfile','benchmark/benchmark.py','tmp.benchmarks/polyglot-benchmark') {
    if (!(Test-Path -LiteralPath (Join-Path $root $required))) { throw "Missing $required. Follow the benchmark setup guide." }
}
$revision = (& git -C $root rev-parse HEAD | Out-String).Trim()
if ($LASTEXITCODE) { throw 'Cannot read Aider revision.' }
$dataset = (& git -C "$root/tmp.benchmarks/polyglot-benchmark" rev-parse HEAD | Out-String).Trim()
if ($LASTEXITCODE) { throw 'Cannot read exercise revision.' }
$image = "playbook-aider-benchmark:$revision-lf"
$base = @('run','--rm','--cap-drop=ALL','--security-opt=no-new-privileges',
    '--memory',"$($MemoryGiB)g",'--memory-swap',"$($MemoryGiB)g",'--pids-limit','512',
    '--add-host=host.docker.internal:host-gateway',
    '--mount',"type=bind,source=$root/tmp.benchmarks,target=/benchmarks",
    '-e','AIDER_DOCKER=1','-e','AIDER_BENCHMARK_DIR=/benchmarks',
    '-e',"LM_STUDIO_API_BASE=http://host.docker.internal:$Port/v1",
    '-e','LM_STUDIO_API_KEY=lm-studio')
if ($Stats) {
    if ($Stats -notmatch '^[a-zA-Z0-9][a-zA-Z0-9._-]*$') { throw 'Stats must be a run directory name.' }
    $command = @('python3','-u','benchmark/benchmark.py','--stats',"/benchmarks/$Stats")
} else {
    $command = @('python3','-u','benchmark/benchmark.py',$Run,'--model',"lm_studio/$Model",
        '--edit-format',$EditFormat,'--threads','1','--tries','2','--num-tests',"$NumTests",
        '--exercises-dir','polyglot-benchmark')
    if ($Keywords) { $command += @('--keywords',$Keywords) }
}
if (!$PSCmdlet.ShouldProcess($root,"Run Aider benchmark with $Model (build=$Build)")) {
    return [pscustomobject]@{AiderRevision=$revision;DatasetRevision=$dataset;Image=$image;Arguments=($base + $image + $command)}
}
if ($Build) {
    $file = [IO.Path]::GetTempFileName()
    try {
        $recipe = [IO.File]::ReadAllText("$root/benchmark/Dockerfile").Replace("`r`n","`n")
        $recipe += "`nRUN sed -i 's/\r$//' /aider/benchmark/*.sh`n"
        [IO.File]::WriteAllText($file,$recipe)
        & docker build --file $file --tag $image $root
        if ($LASTEXITCODE) { throw 'Aider image build failed.' }
    } finally { Remove-Item -LiteralPath $file }
}
& docker @base $image @command
if ($LASTEXITCODE) { throw 'Aider benchmark failed. Inspect its output and run folder.' }
