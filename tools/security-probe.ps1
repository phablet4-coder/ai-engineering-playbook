# Usage: pwsh .ai/tools/security-probe.ps1 -Target <url> [-Network <docker network>] [-Only passive,active,api,checks]
#            [-ApiSpec <openapi file>] [-Paths /login.php,/api/items] [-AuthHeaderEnv <variable name>] [-Minutes 1]
#            [-Path <repo>] [-OutDir <folder>]
#
# Tests a running app in a local Docker container: the runtime half of the security checks. See
# .ai/checklists/security.md, "4. The probe". It only ever tests a local container: the target must be localhost, or a
# container on the Docker network given with -Network (for example http://web:8080 with -Network myapp_default).
# Never a test site, a staging server or production.
#   passive  OWASP ZAP baseline: crawls the app and reports what its pages and headers give away. Sends no attacks.
#   active   OWASP ZAP full scan: crawls, then attacks every page and form (SQL injection, XSS, path traversal...).
#            Slow, and it writes junk into the app's database. Use a throwaway database.
#   api      OWASP ZAP API scan: attacks every operation in an OpenAPI file (-ApiSpec). Also writes junk.
#   checks   This script, through curl: session cookie flags (HttpOnly, SameSite, Secure) and error pages that show
#            database errors (SQLSTATE, ODBC, SQL Server, PDO, psycopg) or stack traces, after a quote in a parameter
#            and on a page that does not exist.
# The default is passive and checks, plus api when -ApiSpec is given.
# Fails on: a ZAP alert of high or medium risk, a cookie without HttpOnly or SameSite (or without Secure over HTTPS), and
# any database error or stack trace in a response. Low and informational alerts are reported. Accept a finding in
# .security-accepted.json with tool "zap" (id: the ZAP plugin id) or "probe" (id: the check id; file: the cookie name or
# the path), with a reason and a review date, as for the scan.
# Signed-in pages: put a test account's header in an environment variable, for example
#   $env:PROBE_AUTH = 'Cookie: PHPSESSID=...'   then   -AuthHeaderEnv PROBE_AUTH
# The value is passed to the containers through the environment and a temp file, never on a command line.
# The full reports are written to -OutDir (default: a temp folder), never to the repo.
# Exit code: 0 nothing failing, 1 findings that fail, 2 the probe could not run.
param(
    [Parameter(Mandatory = $true)][string]$Target,
    [string]$Network,
    [string[]]$Only,
    [string]$ApiSpec,
    [string[]]$Paths = @(),
    [string]$AuthHeaderEnv,
    [int]$Minutes = 1,
    [string]$Path = '.',
    [string]$OutDir
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'security-common.ps1')
$Images = @{
    zap  = 'ghcr.io/zaproxy/zaproxy:2.17.1@sha256:d0fa70b1d435b883ed66ab97f8b50a5406dc75e9fbaeef80a8884293c8f9437c'
    curl = 'curlimages/curl:8.23.0@sha256:3fb7e13e5d179a845c97d78204f3f1064d1907037f26a3ebf91710571151fd93'
}
$PartNames = @('passive', 'active', 'api', 'checks')
$LocalHosts = @('localhost', '127.0.0.1', '::1', '[::1]', 'host.docker.internal')

# --- What to run ---------------------------------------------------------------------------------------------------
if (-not $Only) { $Only = @('passive', 'checks'); if ($ApiSpec) { $Only += 'api' } }
$Only = @($Only -split ',' | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
$bad = @($Only | Where-Object { $PartNames -notcontains $_ })
if ($bad.Count) { Write-Output "Unknown part: $($bad -join ', '). Use passive, active, api, checks."; exit 2 }
if ($Only -contains 'active' -and $Only -contains 'passive') { $Only = @($Only | Where-Object { $_ -ne 'passive' }) }   # the full scan includes it
if ($Only -contains 'api' -and -not $ApiSpec) { Write-Output 'The api part needs -ApiSpec <OpenAPI file>.'; exit 2 }
if ($ApiSpec -and -not (Test-Path -LiteralPath $ApiSpec -PathType Leaf)) { Write-Output "No such file: $ApiSpec (-ApiSpec takes a local OpenAPI file)."; exit 2 }
$Paths = @($Paths -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ } | ForEach-Object { if ($_.StartsWith('/')) { $_ } else { '/' + $_ } })
if ($Minutes -lt 1) { $Minutes = 1 }

# --- Only a local container ----------------------------------------------------------------------------------------
$uri = $null
if (-not [uri]::TryCreate($Target, [UriKind]::Absolute, [ref]$uri) -or ($uri.Scheme -ne 'http' -and $uri.Scheme -ne 'https')) {
    Write-Output "Target must be a full http:// or https:// address, for example http://localhost:8080. Got: $Target"; exit 2
}
$TargetHost = $uri.Host.ToLowerInvariant()
$isLocal = $LocalHosts -contains $TargetHost
if (-not $isLocal -and -not $Network) {
    Write-Output "Refused: $TargetHost is not localhost. The probe only tests a local Docker container: use http://localhost:<port>, or the container's name with -Network <docker network> (see docker network ls)."
    exit 2
}

$null = & docker info --format '{{.ServerVersion}}' 2>&1
if ($LASTEXITCODE -ne 0) { Write-Output 'Docker is not running. Start Docker Desktop and run the probe again.'; exit 2 }

if ($Network) {
    $null = & docker network inspect $Network 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Output "No Docker network named $Network. List them with: docker network ls"; exit 2 }
    if (-not $isLocal) {
        # The host must be a container (or a compose service name) on that network, so a name can never reach the internet.
        $names = New-Object System.Collections.Generic.HashSet[string]
        $ids = @(& docker network inspect $Network --format '{{range $id, $c := .Containers}}{{$id}} {{end}}' 2>$null) -join ' ' -split '\s+' | Where-Object { $_ }
        foreach ($id in $ids) {
            $info = & docker inspect $id --format "{{.Name}}|{{range `$k, `$v := .NetworkSettings.Networks}}{{if eq `$k `"$Network`"}}{{join `$v.Aliases `" `"}} {{join `$v.DNSNames `" `"}}{{end}}{{end}}" 2>$null
            foreach ($n in ($info -replace '^/', '' -split '[|\s]+')) { if ($n) { [void]$names.Add($n.ToLowerInvariant()) } }
        }
        if (-not $names.Contains($TargetHost)) {
            Write-Output "Refused: $TargetHost is not a container on the Docker network $Network. Containers there: $(@($names) -join ', ')"
            exit 2
        }
    }
}

# Inside a container, localhost is the container itself; host.docker.internal is the computer running Docker.
$InnerUrl = $Target.TrimEnd('/')
$NetArgs = @()
if ($Network) { $NetArgs = @('--network', $Network) }
if ($isLocal) {
    $b = [UriBuilder]$uri; $b.Host = 'host.docker.internal'; $InnerUrl = $b.Uri.AbsoluteUri.TrimEnd('/')
    if (-not $Network) { $NetArgs = @('--add-host', 'host.docker.internal:host-gateway') }
}

# --- Folders, accepted findings, the auth header -------------------------------------------------------------------
$Repo = $null
if (Test-Path -LiteralPath $Path -PathType Container) {
    $top = & git -C $Path rev-parse --show-toplevel 2>$null
    $Repo = if ($LASTEXITCODE -eq 0 -and $top) { (Resolve-Path -LiteralPath $top).Path } else { (Resolve-Path -LiteralPath $Path).Path }
}
$err = Read-SecurityAccepted $Repo
if ($err) { Write-Output $err; exit 2 }
$defaultOut = -not $OutDir
if ($defaultOut) { $OutDir = Join-Path ([IO.Path]::GetTempPath()) ('security-probe-' + $TargetHost + '-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
[void][IO.Directory]::CreateDirectory($OutDir)
# The reports describe real weaknesses: in a shared temp folder, only this user may read them.
if ($defaultOut -and -not $IsWindows) { & chmod 0700 $OutDir 2>$null }
$OutDir = (Resolve-Path -LiteralPath $OutDir).Path
# The work folder holds the sign-in header and the raw results. ZAP and curl run as their own users inside the
# containers, so on Linux and macOS the folder itself must be writable by all; its parent is open to this user only,
# so no other user on this computer can reach it. The containers reach it through the mount.
$WorkRoot = Join-Path ([IO.Path]::GetTempPath()) ('security-probe-work-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($WorkRoot)
$Work = Join-Path $WorkRoot 'w'
[void][IO.Directory]::CreateDirectory($Work)
if (-not $IsWindows) {
    & chmod 0700 $WorkRoot 2>$null
    if ($LASTEXITCODE -ne 0) { Write-Output "Could not make $WorkRoot private (chmod 0700)."; exit 2 }
    & chmod 0777 $Work 2>$null
}

$AuthEnv = @()
$AuthFile = $null
if ($AuthHeaderEnv) {
    $raw = [Environment]::GetEnvironmentVariable($AuthHeaderEnv)
    if (-not $raw -or $raw -notmatch '^\s*([A-Za-z0-9-]+)\s*:\s*(.+)$') { Write-Output "The environment variable $AuthHeaderEnv must hold one header, for example 'Cookie: PHPSESSID=...'."; exit 2 }
    $env:ZAP_AUTH_HEADER = $Matches[1]; $env:ZAP_AUTH_HEADER_VALUE = $Matches[2].Trim(); $env:ZAP_AUTH_HEADER_SITE = ([uri]$InnerUrl).Host
    $AuthEnv = @('-e', 'ZAP_AUTH_HEADER', '-e', 'ZAP_AUTH_HEADER_VALUE', '-e', 'ZAP_AUTH_HEADER_SITE')
    $AuthFile = Join-Path $Work 'auth-header.txt'
    [IO.File]::WriteAllText($AuthFile, "$($Matches[1]): $($Matches[2].Trim())`n")
}

function Invoke-Curl([string[]]$CurlArgs, [string]$LogName) {
    $log = Join-Path $OutDir "$LogName.log"
    $all = @('run', '--rm') + $NetArgs + @('-v', "${Work}:/w", $Images.curl) + $CurlArgs
    $out = & docker @all 2> $log
    return @{ Out = ($out -join "`n"); Code = $LASTEXITCODE; Log = $log }
}

$Rows = New-Object System.Collections.Generic.List[object]
$Failed = $false
$Broken = $false
Write-Output "Security probe of $Target$(if ($Network) { " on Docker network $Network" })"

try {

# Is anything answering? A probe of nothing is not a pass.
$r = Invoke-Curl @('-sS', '-k', '-o', '/dev/null', '-w', '%{http_code}', '--max-time', '15', ($InnerUrl + '/')) 'reach'
if ($r.Code -ne 0 -or $r.Out -notmatch '^[1-5]\d\d$') {
    Write-Output "Nothing answers at $Target from inside Docker (curl exit $($r.Code)). Start the app's container first. See $($r.Log)"
    if ($isLocal -and -not $IsWindows -and -not $IsMacOS) { Write-Output 'On Linux, a port published on 127.0.0.1 cannot be reached from another container: use the container name with -Network instead.' }
    exit 2
}

# --- ZAP: passive, active, api -------------------------------------------------------------------------------------
function Invoke-Zap([string]$Part, [string]$ScriptName, [string[]]$ZapArgs) {
    $json = "zap-$Part.json"
    $all = @('run', '--rm') + $NetArgs + $AuthEnv + @('-v', "${Work}:/zap/wrk:rw", $Images.zap, $ScriptName) + $ZapArgs + @('-J', $json, '-r', "zap-$Part.html", '-I', '-s', '-T', '10')
    $log = Join-Path $OutDir "zap-$Part.log"
    $file = Join-Path $Work $json
    # ZAP sometimes fails to start because its own proxy port is still held by its add-on update step. Try once more.
    foreach ($try in 1, 2) {
        & docker @all *> $log
        $code = $LASTEXITCODE
        if ((Test-Path -LiteralPath $file) -or -not (Select-String -LiteralPath $log -Pattern 'Failed to connect to ZAP|Address already in use' -Quiet)) { break }
    }
    if (-not (Test-Path -LiteralPath $file)) { $Rows.Add(@($Part, 'ERROR', "ZAP did not finish (exit $code). See $log")); $script:Broken = $true; return }
    foreach ($ext in 'json', 'html') { $f = Join-Path $Work "zap-$Part.$ext"; if (Test-Path -LiteralPath $f) { Move-Item -LiteralPath $f -Destination $OutDir -Force } }
    $j = Get-Content -LiteralPath (Join-Path $OutDir $json) -Raw | ConvertFrom-Json
    $fail = @(); $report = @(); $acc = 0
    $riskName = @{ '3' = 'high'; '2' = 'medium'; '1' = 'low'; '0' = 'info' }
    foreach ($site in @($j.site)) {
        foreach ($a in @($site.alerts)) {
            if (Find-Accepted 'zap' @([string]$a.pluginid, [string]$a.alertRef) '' '') { $acc++; continue }
            $first = @($a.instances)[0].uri
            $line = "    {0,-6} {1}  {2}  ({3} URL(s), first {4})" -f $riskName[[string]$a.riskcode], $a.pluginid, $a.alert, $a.count, $first
            if ([int]$a.riskcode -ge 2) { $fail += $line } else { $report += $line }
        }
    }
    $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
    $Rows.Add(@($Part, $status, "$($fail.Count) high or medium, $($report.Count) low or info (reported), $acc accepted"))
    foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
    if ($report.Count) { $Rows.Add(@('', '', '  reported, not failing:')); foreach ($l in $report) { $Rows.Add(@('', '', $l)) } }
    if ($fail.Count) { $script:Failed = $true }
}

if ($Only -contains 'passive') { Invoke-Zap 'passive' 'zap-baseline.py' @('-t', $InnerUrl, '-m', "$Minutes") }
if ($Only -contains 'active') { Invoke-Zap 'active' 'zap-full-scan.py' @('-t', $InnerUrl, '-m', "$Minutes") }
if ($Only -contains 'api') {
    $ext = [IO.Path]::GetExtension($ApiSpec); if (-not $ext) { $ext = '.yaml' }
    Copy-Item -LiteralPath $ApiSpec -Destination (Join-Path $Work "openapi$ext")
    # -O points the spec's own server address at the container under test.
    Invoke-Zap 'api' 'zap-api-scan.py' @('-t', "openapi$ext", '-f', 'openapi', '-O', $InnerUrl)
}

# --- checks: cookies and error pages, through curl -----------------------------------------------------------------
if ($Only -contains 'checks') {
    $missing = '/' + [guid]::NewGuid().ToString('N').Substring(0, 12) + '-not-here'
    $reqs = New-Object System.Collections.Generic.List[object]
    foreach ($p in @('/') + $Paths) {
        $reqs.Add(@{ Path = $p; Url = $InnerUrl + $p })
        $sep = if ($p.Contains('?')) { '&' } else { '?' }
        $reqs.Add(@{ Path = "$p (quote in a parameter)"; Url = $InnerUrl + $p + $sep + "id=1%27%22%3C" })
    }
    $reqs.Add(@{ Path = "$missing (missing page)"; Url = $InnerUrl + $missing })
    $reqs.Add(@{ Path = "$missing.php (missing page)"; Url = $InnerUrl + $missing + '.php' })

    $sh = New-Object System.Text.StringBuilder
    $auth = if ($AuthFile) { '-H @/w/auth-header.txt' } else { '' }
    for ($i = 0; $i -lt $reqs.Count; $i++) {
        $u = $reqs[$i].Url -replace "'", "'\''"
        [void]$sh.Append("curl -sS -k --max-time 20 $auth -D /w/h$i.txt -o /w/b$i.txt '$u' || echo fail > /w/e$i.txt`n")
    }
    [IO.File]::WriteAllText((Join-Path $Work 'checks.sh'), $sh.ToString().Replace("`r", ''))
    # The curl image's entrypoint is curl; run the script through sh instead.
    $all = @('run', '--rm') + $NetArgs + @('-v', "${Work}:/w", '--entrypoint', 'sh', $Images.curl, '/w/checks.sh')
    & docker @all *> (Join-Path $OutDir 'checks.log')

    $leakSql = '(?i)SQLSTATE\[|\[Microsoft\]\[ODBC|ODBC Driver \d+ for SQL Server|\bsqlsrv_\w+\(|Incorrect syntax near|Unclosed quotation mark|PDOException|You have an error in your SQL syntax|\bmysqli?_\w+\(\)|pg_query\(|psycopg2?\.|sqlalchemy\.exc|ORA-\d{5}'
    $leakTrace = '(?i)Stack trace:|Fatal error</b>:|Fatal error: |Parse error: | on line <b>\d+</b>|Traceback \(most recent call last\)|File "/[^"]+\.py", line \d+|Werkzeug Debugger|Whoops! There was an error|xdebug-error'
    $fail = @(); $report = @(); $acc = 0; $answered = 0
    $cookies = @{}
    $https = $uri.Scheme -eq 'https'
    for ($i = 0; $i -lt $reqs.Count; $i++) {
        $hf = Join-Path $Work "h$i.txt"; $bf = Join-Path $Work "b$i.txt"
        if (-not (Test-Path -LiteralPath $hf)) { $report += "    no answer  $($reqs[$i].Path)"; continue }
        $answered++
        $head = [IO.File]::ReadAllText($hf)
        $body = if (Test-Path -LiteralPath $bf) { [IO.File]::ReadAllText($bf) } else { '' }
        foreach ($m in [regex]::Matches($head, '(?im)^set-cookie:\s*([^=;\s]+)=[^\r\n]*')) { $cookies[$m.Groups[1].Value] = $m.Value }
        foreach ($leak in @(@{ Id = 'error-leak-sql'; Re = $leakSql; Why = 'shows a database error' }, @{ Id = 'error-leak-trace'; Re = $leakTrace; Why = 'shows a stack trace or PHP error' })) {
            $m = [regex]::Match($head + "`n" + $body, $leak.Re)
            if (-not $m.Success) { continue }
            $p = ($reqs[$i].Path -split ' ')[0]
            if (Find-Accepted 'probe' @($leak.Id) $p '') { $acc++; continue }
            $fail += "    {0}  {1}  {2}: ""{3}""" -f $leak.Id, $reqs[$i].Path, $leak.Why, $m.Value.Trim()
        }
    }
    foreach ($name in ($cookies.Keys | Sort-Object)) {
        $c = $cookies[$name]
        $issues = @()
        if ($c -notmatch '(?i);\s*HttpOnly\b') { $issues += @{ Id = 'cookie-httponly'; Fail = $true; Why = 'no HttpOnly: page scripts can read it' } }
        if ($c -notmatch '(?i);\s*SameSite\s*=\s*(Lax|Strict|None)\b') { $issues += @{ Id = 'cookie-samesite'; Fail = $true; Why = 'no SameSite: set Lax or Strict' } }
        elseif ($c -match '(?i);\s*SameSite\s*=\s*None\b' -and $c -notmatch '(?i);\s*Secure\b') { $issues += @{ Id = 'cookie-samesite'; Fail = $true; Why = 'SameSite=None without Secure' } }
        if ($c -notmatch '(?i);\s*Secure\b') {
            if ($https) { $issues += @{ Id = 'cookie-secure'; Fail = $true; Why = 'no Secure over HTTPS' } }
            else { $issues += @{ Id = 'cookie-secure'; Fail = $false; Why = 'no Secure. Fine over http on localhost; it must be set wherever the app is served over HTTPS' } }
        }
        foreach ($p in $issues) {
            if (Find-Accepted 'probe' @($p.Id) $name '') { $acc++; continue }
            $line = "    {0}  cookie {1}  {2}" -f $p.Id, $name, $p.Why
            if ($p.Fail) { $fail += $line } else { $report += $line }
        }
    }
    if ($answered -eq 0) { $Rows.Add(@('checks', 'ERROR', "no request got an answer. See $(Join-Path $OutDir 'checks.log')")); $Broken = $true }
    else {
        $status = if ($fail.Count) { 'FAIL' } else { 'ok' }
        $Rows.Add(@('checks', $status, "$($fail.Count) failing, $($report.Count) reported, $acc accepted ($answered request(s), $($cookies.Count) cookie(s))"))
        foreach ($l in $fail) { $Rows.Add(@('', '', $l)) }
        if ($report.Count) { $Rows.Add(@('', '', '  reported, not failing:')); foreach ($l in $report) { $Rows.Add(@('', '', $l)) } }
        if ($fail.Count) { $Failed = $true }
    }
}

} finally {
    if ($AuthHeaderEnv) { Remove-Item Env:ZAP_AUTH_HEADER, Env:ZAP_AUTH_HEADER_VALUE, Env:ZAP_AUTH_HEADER_SITE -ErrorAction SilentlyContinue }
    Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction SilentlyContinue
}

$toolOf = @{ passive = 'zap'; active = 'zap'; api = 'zap'; checks = 'probe' }
Add-UnusedAcceptedWarnings @($Only | ForEach-Object { $toolOf[$_] } | Select-Object -Unique)
Write-SecurityRows $Rows
Write-Output "Full reports (keep private, never commit): $OutDir"

if ($Broken) { exit 2 }
if ($Failed) { exit 1 }
exit 0
