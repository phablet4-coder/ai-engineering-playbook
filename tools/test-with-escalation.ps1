# Runs the project's tests. When the same tests keep failing, asks a cloud model
# for a second opinion and appends its advice to the test output.
#
# Use it as the local harness's test command, for example in .aider.conf.yml:
#   test-cmd: pwsh -NoProfile -ExecutionPolicy Bypass -File .ai/tools/test-with-escalation.ps1 docker compose run --rm api composer test
#
# Escalation is OFF unless the project root has an escalation.json:
#   { "provider": "claude", "after_failures": 2 }
# provider: "claude" (Claude Code) or "agy" (Antigravity).
# For one session, the AI_ESCALATE environment variable overrides the file: claude, agy or off.
#
# The cloud model gets the task file, the files changed against main and the test
# output. Files and folders whose names start with a dot are never sent.
# The cloud model is asked for advice only and does not work in the project: it runs
# in a temp folder that holds only the question, read-only (claude) or in plan mode (agy).
#
# Everything after the script path is the test command. Do not wrap it in quotes:
# Aider's shell strips them.
$TestCmd = ($args -join " ").Trim()
if (-not $TestCmd) {
    Write-Output "[escalation] No test command given. Usage: test-with-escalation.ps1 <test command>"
    exit 2
}
$BaseBranch = if ($env:AI_BASE_BRANCH) { $env:AI_BASE_BRANCH } else { "main" }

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

$gitDir = (git rev-parse --git-dir 2>$null)
if (-not $gitDir) { exit $testExit }
$stateFile = Join-Path $gitDir "ai-escalation-state.json"

if ($testExit -eq 0) {
    Remove-Item $stateFile -ErrorAction SilentlyContinue
    exit 0
}

# --- 2. Is escalation switched on? -------------------------------------------
$provider = $null
$afterFailures = 2
if (Test-Path "escalation.json") {
    try {
        $config = Get-Content "escalation.json" -Raw | ConvertFrom-Json
        if ($config.provider) { $provider = [string]$config.provider }
        if ($config.after_failures) { $afterFailures = [int]$config.after_failures }
    } catch {
        Write-Output "`n[escalation] escalation.json is not valid JSON. Escalation skipped."
        exit $testExit
    }
}
if ($env:AI_ESCALATE) { $provider = $env:AI_ESCALATE }
if (-not $provider -or $provider -eq "off") { exit $testExit }
if ($provider -ne "claude" -and $provider -ne "agy") {
    Write-Output "`n[escalation] Unknown provider '$provider'. Use claude, agy or off."
    exit $testExit
}

# --- 3. Count runs where the same tests failed again --------------------------
# PHPUnit lists failures as "1) Class::test ...", pytest as "FAILED path::test ..." or "ERROR path::test ...".
# Without such lines, fall back to one bucket.
$failing = @([regex]::Matches($output, '(?m)^(?:\d+\)|FAILED|ERROR) (\S+)') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Unique)
if ($failing.Count -eq 0) { $failing = @("unparsed-failure") }

$count = 1
if (Test-Path $stateFile) {
    try {
        $state = Get-Content $stateFile -Raw | ConvertFrom-Json
        $repeated = @($failing | Where-Object { @($state.failing) -contains $_ })
        if ($repeated.Count -gt 0) { $count = [int]$state.count + 1 }
    } catch { }
}

if ($count -lt $afterFailures) {
    @{ count = $count; failing = $failing } | ConvertTo-Json | Set-Content $stateFile
    exit $testExit
}

# --- 4. Build the question ----------------------------------------------------
function Limit([string]$text, [int]$max) {
    if ($text.Length -le $max) { return $text }
    return $text.Substring(0, $max) + "`n[... cut ...]"
}

$branch = (git rev-parse --abbrev-ref HEAD 2>$null)
$taskId = if ($branch -match '(\d{3,})') { $Matches[1] } else { "" }
$taskFile = $null
if ($taskId) { $taskFile = Get-ChildItem ".ai/tasks" -Filter "$taskId*.md" -ErrorAction SilentlyContinue | Select-Object -First 1 }
if (-not $taskFile) { $taskFile = Get-ChildItem ".ai/tasks" -Filter "*.md" -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1 }

$changed = @(git diff --name-only $BaseBranch 2>$null) + @(git ls-files --others --exclude-standard 2>$null)
$changed = @($changed | Where-Object { $_ -and (Test-Path $_ -PathType Leaf) -and $_ -notmatch '^(\.|tests?/|vendor/|node_modules/)' -and $_ -notmatch '(\.lock|^escalation\.json)$' } | Sort-Object -Unique | Select-Object -First 8)

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine("A small local model is implementing a task and the same tests have failed $count times in a row.")
[void]$sb.AppendLine("Give a second opinion. Rules for your answer:")
[void]$sb.AppendLine("- Diagnose the cause of the failing tests and say what to change, by file and function.")
[void]$sb.AppendLine("- Advice only. Do not write the full corrected file. A line or two of code is fine.")
[void]$sb.AppendLine("- Be concrete about the order of steps, because the local model does not infer order.")
[void]$sb.AppendLine("- Plain text, under 200 words. Do not edit any files.")
[void]$sb.AppendLine("- The tests are correct and must not be changed.")
if ($taskFile) {
    [void]$sb.AppendLine("`n===== TASK ($($taskFile.Name)) =====")
    [void]$sb.AppendLine((Limit (Get-Content $taskFile.FullName -Raw -Encoding UTF8) 8000))
}
foreach ($file in $changed) {
    [void]$sb.AppendLine("`n===== FILE $file =====")
    [void]$sb.AppendLine((Limit (Get-Content $file -Raw -Encoding UTF8) 8000))
}
[void]$sb.AppendLine("`n===== TEST OUTPUT =====")
$tail = if ($output.Length -gt 6000) { $output.Substring($output.Length - 6000) } else { $output }
[void]$sb.AppendLine($tail)
$prompt = $sb.ToString()

# --- 5. Ask the cloud model, from an empty temp folder -------------------------
$work = Join-Path ([IO.Path]::GetTempPath()) ("ai-escalation-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $work | Out-Null
[IO.File]::WriteAllText((Join-Path $work "question.md"), $prompt, $utf8)

Write-Output "`n[escalation] Same tests failed $count times. Asking $provider for a second opinion."
Write-Output "[escalation] Sent: the task file, $($changed.Count) changed file(s) and the test output."

$advice = ""
Push-Location $work
try {
    if ($provider -eq "claude") {
        # Read is the only tool, and this folder holds nothing but the question.
        # (An empty tool list would be --tools "", but Windows PowerShell drops empty arguments.)
        $advice = (Get-Content "question.md" -Raw -Encoding UTF8 | claude -p --tools "Read" 2>"stderr.txt" | Out-String)
    } else {
        $advice = (agy --mode plan --print-timeout 180s "-p=Read the file question.md in the current directory and answer it. Output only your answer." 2>"stderr.txt" | Out-String)
    }
    if (-not $advice.Trim() -and (Test-Path "stderr.txt")) {
        $problem = (Get-Content "stderr.txt" -TotalCount 3 | Out-String).Trim()
        if ($problem) { Write-Output "[escalation] $provider said: $problem" }
    }
} catch {
    $advice = ""
} finally {
    Pop-Location
    Remove-Item $work -Recurse -Force -ErrorAction SilentlyContinue
}

if ($advice.Trim()) {
    Write-Output "`n===== SECOND OPINION from $provider (advice only; you make the change) ====="
    Write-Output $advice.Trim()
    Write-Output "===== END SECOND OPINION ====="
    # Start counting again, so the next escalation needs fresh repeated failures.
    @{ count = 0; failing = $failing } | ConvertTo-Json | Set-Content $stateFile
} else {
    Write-Output "[escalation] No answer from $provider. Continue without it, or stop and write HANDOFF.md."
    @{ count = $count; failing = $failing } | ConvertTo-Json | Set-Content $stateFile
}

exit $testExit
