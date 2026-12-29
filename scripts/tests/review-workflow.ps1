# Run from any folder with PowerShell 7 and Git. The provider and scanner are simulated.
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$scratch = Join-Path $tempRoot ('playbook-review-' + [guid]::NewGuid())
$savedProvider = $env:AI_ESCALATE
$savedOrg = $env:PLAYBOOK_IGNORE_ORG

function Assert-True([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw $Message }
    Write-Output "  ok  $Message"
}

function Invoke-FixtureGit([string]$Repo) {
    & git -C $Repo @args
    if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the Git test fixture.' }
}

function claude { $providerCalls.Add('claude') }
function agy { $providerCalls.Add('agy') }
function docker {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'info') { return 'fixture' }
    if ($args[0] -eq 'context') { return 'unix:///var/run/docker.sock' }
    if ($args[0] -ne 'run') { throw 'Unexpected Docker call in the scanner fixture.' }
    return $semgrepResponse
}

try {
    $source = Join-Path $scratch 'source'
    $target = Join-Path $scratch 'target'
    $nested = Join-Path $source 'core/local'
    [void][IO.Directory]::CreateDirectory($nested)
    [void][IO.Directory]::CreateDirectory((Join-Path $source 'scripts'))
    [void][IO.Directory]::CreateDirectory((Join-Path $source 'templates'))
    Copy-Item -LiteralPath (Join-Path $root 'scripts/sync-playbook.ps1') -Destination (Join-Path $source 'scripts')
    Copy-Item -LiteralPath (Join-Path $root 'templates/aider.conf.yml') -Destination (Join-Path $source 'templates')
    Set-Content -LiteralPath (Join-Path $source '.gitignore') -Value '.env'
    Set-Content -LiteralPath (Join-Path $source 'core/Shared rules.md') -Value 'tracked rules'
    Set-Content -LiteralPath (Join-Path $source '.env') -Value 'synthetic fixture'
    Set-Content -LiteralPath (Join-Path $nested '.env') -Value 'synthetic fixture'
    Set-Content -LiteralPath (Join-Path $source 'core/scratch.md') -Value 'untracked fixture'
    Set-Content -LiteralPath (Join-Path $source 'scratch.md') -Value 'tracked outside the copy list'
    Invoke-FixtureGit $source init -q -b main
    Invoke-FixtureGit $source add -- .gitignore scripts templates 'core/Shared rules.md' scratch.md
    Invoke-FixtureGit $source -c user.name=Fixture -c user.email=fixture@example.invalid -c commit.gpgsign=false commit -qm fixture
    $env:PLAYBOOK_IGNORE_ORG = '1'
    $sync = Join-Path $source 'scripts/sync-playbook.ps1'
    $null = & $sync -Target $target
    Assert-True ((Get-Content -LiteralPath (Join-Path $target '.ai/core/Shared rules.md')) -eq 'tracked rules') 'sync copies tracked project rules'
    foreach ($path in '.ai/.env', '.ai/core/local/.env', '.ai/core/scratch.md', '.ai/scratch.md') {
        Assert-True (-not (Test-Path -LiteralPath (Join-Path $target $path))) "sync leaves out $path"
    }
    $agents = Join-Path $target 'AGENTS.md'
    Assert-True ((Get-Content -LiteralPath $agents -Raw) -match 'Codex:.*design-review\.md') 'new projects route Codex to the design review checklist'
    Set-Content -LiteralPath $agents -Value 'project-specific instructions'
    $null = & $sync -Target $target
    Assert-True ((Get-Content -LiteralPath $agents) -eq 'project-specific instructions') 'sync preserves an existing AGENTS.md'

    $env:AI_ESCALATE = 'claude'
    $providerCalls = [Collections.Generic.List[string]]::new()
    $tasks = Join-Path $source '.ai/tasks'
    [void][IO.Directory]::CreateDirectory($tasks)
    Set-Content -LiteralPath (Join-Path $tasks '0010-other.md') -Value 'another task'
    Invoke-FixtureGit $source switch -qc local/001
    $wrapper = Join-Path $root 'tools/test-with-escalation.ps1'
    $failure = if ($IsWindows) { 'echo FAILED smoke&& exit /b 7' } else { 'echo FAILED smoke; exit 7' }
    Push-Location $source
    try {
        $output = & $wrapper $failure | Out-String
        Assert-True ($LASTEXITCODE -eq 7 -and $output -match 'Expected one task file') 'escalation rejects another task with the same ID prefix'
        Set-Content -LiteralPath (Join-Path $tasks '001-first.md') -Value 'synthetic task text'
        Set-Content -LiteralPath (Join-Path $tasks '001-second.md') -Value 'ambiguous task'
        $output = & $wrapper $failure | Out-String
        Assert-True ($LASTEXITCODE -eq 7 -and $output -match 'Expected one task file') 'escalation rejects two matches for the same ID'
        Remove-Item -LiteralPath (Join-Path $tasks '001-second.md')
        $output = & $wrapper $failure | Out-String
        Assert-True ($LASTEXITCODE -eq 7 -and $output -notmatch 'Ask the owner') 'escalation waits for a repeated failure'
        $output = & $wrapper $failure | Out-String
        Assert-True ($LASTEXITCODE -eq 7 -and $output -match '001-first\.md.*Ask the owner') 'escalation names the exact task and preserves the failing exit code'
        Assert-True ($providerCalls.Count -eq 0 -and $output -notmatch 'synthetic task text') 'escalation neither opens a provider nor includes task content in the output'
        $null = & $wrapper 'echo pass'
        Assert-True ($LASTEXITCODE -eq 0 -and -not (Test-Path -LiteralPath '.git/ai-escalation-state.json')) 'passing tests clear the reminder state'
    } finally {
        Pop-Location
    }

    $scan = Join-Path $root 'tools/security-scan.ps1'
    $reportDir = Join-Path $scratch 'scan'
    $semgrepResponse = '{"results":[],"errors":[{"type":"Syntax error","path":"example.py"}]}'
    $output = & $scan -Path $source -Only code -OutDir $reportDir | Out-String
    if ($LASTEXITCODE -ne 2 -or $output -notmatch 'scan incomplete') { throw "Expected an incomplete scan (exit 2). Got exit ${LASTEXITCODE}.`n$output" }
    Write-Output '  ok  Semgrep errors block the gate even when the scanner exits zero'
    $semgrepResponse = '{"results":[],"errors":[]}'
    $output = & $scan -Path $source -Only code -OutDir $reportDir | Out-String
    Assert-True ($LASTEXITCODE -eq 0 -and $output -match 'code\s+ok') 'a complete scan with no findings passes'
    $semgrepResponse = '{"results":[{"check_id":"fixture","path":"example.py","start":{"line":1},"extra":{"severity":"ERROR"}}],"errors":[]}'
    $output = & $scan -Path $source -Only code -OutDir $reportDir | Out-String
    Assert-True ($LASTEXITCODE -eq 1 -and $output -match 'code\s+FAIL') 'an ERROR finding still fails the gate'
} finally {
    $env:AI_ESCALATE = $savedProvider
    $env:PLAYBOOK_IGNORE_ORG = $savedOrg
    if ((Split-Path $scratch -Parent) -eq (Split-Path (Join-Path $tempRoot 'fixture') -Parent)) {
        Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction SilentlyContinue
    }
}

exit 0
