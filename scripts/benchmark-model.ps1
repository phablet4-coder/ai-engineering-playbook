#requires -Version 7.2
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._/-]*$')][string]$Model,
    [ValidateRange(1,30)][int]$Limit = 30,
    [ValidateRange(1,65535)][int]$Port = 1234,
    [ValidateRange(1,600)][int]$TimeoutSeconds = 90
)
$ErrorActionPreference = 'Stop'
$cases = Get-Content "$PSScriptRoot/../benchmarks/local-v1.json" -Raw | ConvertFrom-Json
$uri = "http://127.0.0.1:$Port/v1/chat/completions"
$clock = [Diagnostics.Stopwatch]::StartNew()
$tokens = 0
$rows = foreach ($case in $cases | Select-Object -First $Limit) {
    $start = $clock.Elapsed.TotalSeconds
    $passed = $false
    $failedRequest = $false
    $messages = @(
        @{role='system';content='Return only the missing token or answer. No explanation, quotes or Markdown.'}
        @{role='user';content=$case.prompt}
    )
    foreach ($attempt in 1,2) {
        $body = @{model=$Model;messages=$messages;temperature=0;max_tokens=48} | ConvertTo-Json -Depth 6
        try {
            $result = Invoke-RestMethod -Uri $uri -NoProxy -MaximumRedirection 0 -Method Post -Body $body -ContentType 'application/json' -TimeoutSec $TimeoutSeconds
            $reply = $result.choices[0].message.content.Trim()
            $tokens += [int]$result.usage.completion_tokens
        } catch {
            Write-Warning "Request failed for $Model. Check the local server, identifier and timeout."
            $failedRequest = $true
            break
        }
        if ($reply -ceq $case.answer) { $passed = $true; break }
        $messages += @{role='assistant';content=$reply}
        $messages += @{role='user';content='Exact answer check failed. Try once more. Return only the answer.'}
    }
    [pscustomobject]@{
        area=$case.area; passed=$passed; attempts=$attempt; error=$failedRequest
        seconds=[math]::Round($clock.Elapsed.TotalSeconds - $start,3)
    }
    if ($failedRequest) { break }
}
$elapsed = $clock.Elapsed.TotalSeconds
$rows = @($rows)
[pscustomobject]@{
    suite='local-v1'; model=$Model; total=$rows.Count
    firstPass=@($rows | Where-Object { $_.passed -and $_.attempts -eq 1 }).Count
    passed=@($rows | Where-Object passed).Count
    errors=@($rows | Where-Object error).Count
    seconds=[math]::Round($elapsed,3); completionTokens=$tokens
    cases=$rows
}
