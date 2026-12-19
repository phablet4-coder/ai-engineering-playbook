# Runs the project's tests. After repeated failures, prompts the owner to review a request for a second opinion.
# Use it as the test command in .aider.conf.yml. See decisions/tool-roles.md for the escalation settings.
# The wrapper does not collect or send files or output to a cloud provider.
#
# Everything after the script path is the test command. Do not wrap it in quotes:
# Aider's shell strips them.
$TestCmd = ($args -join " ").Trim()
if (-not $TestCmd) {
    Write-Output "[escalation] No test command given. Usage: test-with-escalation.ps1 <test command>"
    exit 2
}

$ErrorActionPreference = "Continue"
$utf8 = New-Object System.Text.UTF8Encoding $false
$OutputEncoding = $utf8
# Without a console (some harnesses), setting the console encoding throws; the default is then fine.
try { [Console]::OutputEncoding = $utf8 } catch { }

# --- 1. Run the tests -------------------------------------------------------
# The test command is one shell line: cmd on Windows, sh on macOS and Linux. Keep it a plain command that reads the
# same in both (docker compose run ...): no %VAR% or $VAR, no shell-specific quoting.
# The whole line's stderr is merged, not just its last command's: (...) in cmd, exec 2>&1 in sh.
if ($env:OS -eq "Windows_NT") { $output = (cmd /c "($TestCmd) 2>&1" | Out-String) }
else { $output = (/bin/sh -c "exec 2>&1; $TestCmd" | Out-String) }
$testExit = $LASTEXITCODE
Write-Output $output.TrimEnd()

$gitDir = (git rev-parse --absolute-git-dir 2>$null)
if (-not $gitDir) { exit $testExit }
$stateFile = Join-Path $gitDir "ai-escalation-state.json"

if ($testExit -eq 0) {
    Remove-Item $stateFile -ErrorAction SilentlyContinue
    exit 0
}

# --- 2. Is escalation switched on? -------------------------------------------
$provider = $null
$afterFailures = 2
$project = git rev-parse --show-toplevel 2>$null
if (-not $project) { exit $testExit }
$configPath = Join-Path $project "escalation.json"
if (Test-Path -LiteralPath $configPath) {
    try {
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        if ($config.provider) { $provider = [string]$config.provider }
        if ($null -ne $config.after_failures) { $afterFailures = [int]$config.after_failures }
        if ($afterFailures -lt 2) { throw "after_failures must be at least 2" }
    } catch {
        Write-Output "`n[escalation] escalation.json is invalid. Escalation skipped."
        exit $testExit
    }
}
if ($env:AI_ESCALATE) { $provider = $env:AI_ESCALATE }
if (-not $provider -or $provider -eq "off") { exit $testExit }
if ($provider -ne "claude" -and $provider -ne "agy") {
    Write-Output "`n[escalation] Unknown provider '$provider'. Use claude, agy or off."
    exit $testExit
}

# --- 3. Find the one task named by the local branch ----------------------------
$branch = git rev-parse --abbrev-ref HEAD 2>$null
if ($branch -cnotmatch '\Alocal/([0-9]+)\z') {
    Write-Output "[escalation] Use a local/<id> branch to request a second opinion."
    exit $testExit
}
$taskId = $Matches[1]
$taskFiles = @(Get-ChildItem -LiteralPath (Join-Path $project ".ai/tasks") -Filter "*.md" -File -ErrorAction SilentlyContinue |
    Where-Object { $_.Name -cmatch "\A$taskId(?:-.+)?\.md\z" })
if ($taskFiles.Count -ne 1) {
    Write-Output "[escalation] Expected one task file for local/$taskId. Review skipped."
    exit $testExit
}
$taskName = $taskFiles[0].Name

# --- 4. Count runs where the same tests failed again ---------------------------
# PHPUnit lists failures as "1) Class::test ...", pytest as "FAILED path::test ..." or "ERROR path::test ...".
# Without such lines, fall back to one bucket.
$failing = @([regex]::Matches($output, '(?m)^(?:\d+\)|FAILED|ERROR) (\S+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
if ($failing.Count -eq 0) { $failing = @("unparsed-failure") }

$count = 1
if (Test-Path $stateFile) {
    try {
        $state = Get-Content $stateFile -Raw | ConvertFrom-Json
        if ($state.task -ceq $taskName -and
            -not (Compare-Object $failing @($state.failing) -CaseSensitive)) {
            $count = [int]$state.count + 1
        }
    } catch { }
}

@{ task = $taskName; count = $count; failing = $failing } |
    ConvertTo-Json | Set-Content -LiteralPath $stateFile

if ($count -eq $afterFailures) {
    Write-Output "`n[escalation] Tests for $taskName failed $count times. Ask the owner to prepare and review a short request for $provider."
    Write-Output "[escalation] Share only the approved request. See .ai/decisions/tool-roles.md."
}

exit $testExit
