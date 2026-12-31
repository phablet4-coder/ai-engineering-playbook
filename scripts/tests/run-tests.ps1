# Usage: pwsh ~/github/ai-playbook/scripts/tests/run-tests.ps1 [-Templates]
#
# Tests for check-standard.ps1 exception files, retrofit-plan.ps1 and add-mcp.ps1 (add-mcp.ps1 needs pwsh on PATH). Each case copies fixtures/base (a tiny fake
# project with three known FAILs: php.version, sql.migrations, sql.tests) into a new folder in the system temp folder,
# adds the case's exception files from fixtures/exceptions/<case>/ to its .ai/decisions/, runs the scripts and checks
# the result. Nothing in the playbook or any project is changed; the temp folders are deleted afterwards.
# -Templates also runs both template repositories (~/github/orga-desktop-template and
# ~/github/orga-web-desktop-template) with -Template and expects 0 FAIL and 0 ACCEPTED.
# Exit code 0 when every test passes. Run it from any folder. Runs in PowerShell 7 (pwsh) on Windows, macOS and Linux,
# and in Windows PowerShell 5.1.
param([switch]$Templates)

$ErrorActionPreference = 'Stop'
# These tests use the example organizations. In an organization playbook (org/org.json) the scripts still run as the
# base playbook would; the organization playbook section below, and org/tests/run-tests.ps1, turn that off.
$IgnoreOrgBefore = $env:PLAYBOOK_IGNORE_ORG
$env:PLAYBOOK_IGNORE_ORG = '1'
$Here = $PSScriptRoot
$Scripts = Split-Path -Parent $Here
$Check = Join-Path $Scripts 'check-standard.ps1'
$Plan = Join-Path $Scripts 'retrofit-plan.ps1'
$Base = Join-Path $Here 'fixtures/base'
$Cases = Join-Path $Here 'fixtures/exceptions'
$script:Passed = 0
$script:Failed = 0
$script:Temps = New-Object System.Collections.ArrayList

function Assert-True([bool]$Condition, [string]$Name) {
    if ($Condition) { $script:Passed++; Write-Output "  ok    $Name" }
    else { $script:Failed++; Write-Output "  FAIL  $Name" }
}

$script:Approved = (Get-Date).AddDays(-10).ToString('yyyy-MM-dd')
$script:Review = (Get-Date).AddDays(300).ToString('yyyy-MM-dd')
$script:ReviewTooLate = (Get-Date).AddDays(390).ToString('yyyy-MM-dd')

function New-Fixture([string]$Case) {
    $dir = Join-Path ([IO.Path]::GetTempPath()) ('playbook-test-' + [guid]::NewGuid().ToString('N').Substring(0, 10))
    Copy-Item -LiteralPath $Base -Destination $dir -Recurse
    if ($Case) {
        Copy-Item -Path (Join-Path (Join-Path $Cases $Case) '*') -Destination (Join-Path $dir '.ai/decisions')
        # Fixtures hold placeholder dates so they never go stale: {{APPROVED}} is 10 days ago, {{REVIEW}} is 300 days
        # from now (inside the one-year limit), {{REVIEW_TOO_LATE}} is 400 days after approval.
        Get-ChildItem -LiteralPath (Join-Path $dir '.ai/decisions') -Filter 'exception-*.md' | ForEach-Object {
            $t = [IO.File]::ReadAllText($_.FullName)
            $t = $t.Replace('{{APPROVED}}', $script:Approved).Replace('{{REVIEW}}', $script:Review).Replace('{{REVIEW_TOO_LATE}}', $script:ReviewTooLate)
            [IO.File]::WriteAllText($_.FullName, $t)
        }
    }
    [void]$script:Temps.Add($dir)
    return $dir
}

function Invoke-CheckJson([string]$Dir, [switch]$Tpl, [string[]]$Ref = @()) {
    $a = @{ Target = $Dir; Json = $true }
    if ($Tpl) { $a.Template = $true }
    if ($Ref.Count -gt 0) { $a.Reference = $Ref }
    $raw = (& $Check @a) -join "`n"
    $code = $LASTEXITCODE
    $r = $raw | ConvertFrom-Json
    $r | Add-Member -NotePropertyName exitCode -NotePropertyValue $code
    return $r
}

function Get-Status($Report, [string]$Id) { return @($Report.checks | Where-Object { $_.id -eq $Id } | ForEach-Object { $_.status }) }
function Get-Line($Report, [string]$Id) { return @($Report.checks | Where-Object { $_.id -eq $Id }) }

try {
    Write-Output 'no exception files'
    $r = Invoke-CheckJson (New-Fixture '')
    Assert-True ($r.counts.FAIL -eq 3) 'three FAILs in the base fixture'
    Assert-True ($r.counts.ACCEPTED -eq 0) 'counts.ACCEPTED is 0'
    Assert-True ($r.exitCode -eq 1) 'exit code 1'
    Assert-True (@($r.exceptions).Count -eq 0) 'exceptions is an empty list'
    Assert-True (@(Get-Line $r 'exceptions.invalid').Count + @(Get-Line $r 'exceptions.unused').Count -eq 0) 'no exceptions.* lines'
    foreach ($k in 'tool', 'target', 'template', 'playbookVersion', 'versionsFile', 'result', 'counts', 'checks') {
        Assert-True ($null -ne $r.PSObject.Properties[$k]) "JSON still has '$k'"
    }

    Write-Output 'valid accepted exception'
    $d = New-Fixture 'valid'
    $r = Invoke-CheckJson $d
    Assert-True ($r.counts.FAIL -eq 0) 'no FAIL left'
    Assert-True ($r.counts.ACCEPTED -eq 3) 'three ACCEPTED'
    Assert-True ($r.exitCode -eq 0) 'exit code 0'
    $p = @(Get-Line $r 'php.version')
    Assert-True ($p[0].status -eq 'ACCEPTED' -and $p[0].originalStatus -eq 'FAIL') 'php.version ACCEPTED, was FAIL'
    Assert-True ($p[0].exception -eq '.ai/decisions/exception-legacy-sql.md' -and $p[0].kind -eq 'accepted') 'names the exception file and kind'
    Assert-True ($p[0].message -match 'PHP 8\.2') 'keeps the original message'
    Assert-True (@($r.exceptions)[0].state -eq 'valid') 'exception state valid'
    Assert-True ((Get-Status $r 'sql.purge') -contains 'WARN') 'unlisted WARN stays WARN'
    $text = (& $Check -Target $d) -join "`n"
    Assert-True ($text -match '(?m)^ACCEPTED\s+php\.version\s.*\(was FAIL; accepted; exception \.ai/decisions/exception-legacy-sql\.md, review by ' + [regex]::Escape($script:Review) + '\)') 'text line shows ACCEPTED with the file'
    Assert-True ($text -match 'Result: PASS with warnings \(\d+ pass, \d+ warn, 0 fail, \d+ skip, 3 accepted\)') 'text summary counts accepted'

    Write-Output 'expired exception'
    $r = Invoke-CheckJson (New-Fixture 'expired')
    Assert-True ((Get-Status $r 'php.version') -contains 'FAIL') 'php.version stays FAIL'
    $e = @(Get-Line $r 'exceptions.expired')
    Assert-True ($e.Count -eq 1 -and $e[0].status -eq 'WARN' -and $e[0].file -eq '.ai/decisions/exception-old-php.md') 'WARN exceptions.expired names the file'
    Assert-True ($e[0].message -match '2020-01-01') 'says which date passed'
    Assert-True ($r.exitCode -eq 1 -and $r.counts.ACCEPTED -eq 0) 'exit code 1, nothing accepted'

    Write-Output 'review date more than a year after approval'
    $r = Invoke-CheckJson (New-Fixture 'toolong')
    Assert-True ((Get-Status $r 'php.version') -contains 'FAIL') 'php.version stays FAIL'
    $i = @(Get-Line $r 'exceptions.invalid')
    Assert-True ($i.Count -eq 1 -and $i[0].message -match 'more than one year after the approval date') 'WARN exceptions.invalid says the review is too far away'
    Assert-True ($r.counts.ACCEPTED -eq 0 -and $r.exitCode -eq 1) 'nothing accepted, exit code 1'

    Write-Output 'malformed exceptions'
    $r = Invoke-CheckJson (New-Fixture 'malformed')
    Assert-True ((Get-Status $r 'php.version') -contains 'FAIL' -and (Get-Status $r 'sql.tests') -contains 'FAIL') 'listed checks stay FAIL'
    $inv = @(Get-Line $r 'exceptions.invalid')
    Assert-True ($inv.Count -eq 2) 'one exceptions.invalid per bad file'
    $bad = @($inv | Where-Object { $_.file -like '*exception-bad-fields.md' })
    Assert-True ($bad.Count -eq 1 -and $bad[0].message -match 'Kind must be accepted or later' -and $bad[0].message -match 'Approved by must be' -and $bad[0].message -match 'Review by is not a YYYY-MM-DD date') 'names every bad field'
    $nu = @($inv | Where-Object { $_.file -like '*exception-later-no-until.md' })
    Assert-True ($nu.Count -eq 1 -and $nu[0].message -match 'no Until line') 'later without Until is invalid'
    Assert-True ($r.counts.ACCEPTED -eq 0 -and $r.exitCode -eq 1) 'nothing accepted, exit code 1'

    Write-Output 'unused id'
    $r = Invoke-CheckJson (New-Fixture 'unused')
    Assert-True ((Get-Status $r 'php.version') -contains 'ACCEPTED') 'php.version ACCEPTED'
    $u = @(Get-Line $r 'exceptions.unused')
    Assert-True ($u.Count -eq 1 -and $u[0].status -eq 'WARN' -and $u[0].message -match 'colours\.primary') 'WARN exceptions.unused for colours.primary'

    Write-Output 'later exception (bullet and bold form)'
    $r = Invoke-CheckJson (New-Fixture 'later')
    $p = @(Get-Line $r 'php.version')
    Assert-True ($p[0].status -eq 'ACCEPTED' -and $p[0].kind -eq 'later' -and $p[0].until -eq 'the move to Azure') 'ACCEPTED, kind later, until the move to Azure'
    Assert-True ((Get-Status $r 'sql.migrations') -contains 'FAIL') 'unlisted FAIL stays FAIL'

    Write-Output 'edge cases (inline comment, "replace" in Until, comma in a name, bold date, two Check lines, hidden headers)'
    $r = Invoke-CheckJson (New-Fixture 'edge')
    $p = @(Get-Line $r 'php.version')
    Assert-True ($p[0].status -eq 'ACCEPTED' -and $p[0].until -eq 'replace the old host') 'valid edge file accepts php.version, Until kept'
    $ex = @($r.exceptions | Where-Object { $_.file -like '*exception-a-valid-edge.md' })
    Assert-True ($ex[0].approvedBy -eq 'Smith, Jane' -and $ex[0].approvedOn -eq $script:Approved -and $ex[0].reviewBy -eq $script:Review) 'name with a comma and bold date parsed'
    $inv = @(Get-Line $r 'exceptions.invalid')
    Assert-True (@($inv | Where-Object { $_.file -like '*two-checks.md' -and $_.message -match "more than one 'Check' line" }).Count -eq 1) 'two Check lines make the file invalid'
    Assert-True (@($inv | Where-Object { $_.file -like '*commented.md' -and $_.message -match 'no Check line' }).Count -eq 1) 'header lines inside a comment are ignored'
    Assert-True ((Get-Status $r 'sql.tests') -contains 'FAIL' -and (Get-Status $r 'sql.migrations') -contains 'FAIL') 'their checks stay FAIL'

    Write-Output 'template placeholders are not an exception'
    $d = New-Fixture ''
    Copy-Item -LiteralPath (Join-Path (Split-Path -Parent $Scripts) 'templates/exception.md') -Destination (Join-Path $d '.ai/decisions/exception-copied-template.md')
    $r = Invoke-CheckJson $d
    $inv = @(Get-Line $r 'exceptions.invalid')
    Assert-True ($inv.Count -eq 1 -and $inv[0].message -match 'placeholder') 'an unfilled template copy is invalid'
    Assert-True ($r.counts.ACCEPTED -eq 0) 'and accepts nothing'

    Write-Output 'SQL REPLACE() and WITH REPLACE are not placeholders'
    $d = New-Fixture ''
    Set-Content -LiteralPath (Join-Path $d 'db/050-text.sql') -Encoding UTF8 -Value @(
        "SELECT LOWER(REPLACE(Code, '_', ' ')) AS PlainText FROM dbo.Codes;",
        "SELECT REPLACE (Name, 'a', 'b') FROM dbo.Codes;",
        "-- RESTORE DATABASE Sample FROM DISK = 'x.bak' WITH REPLACE.")
    $r = Invoke-CheckJson $d
    $ph = @(Get-Line $r 'placeholders.code' | Where-Object { $_.file -match '050-text' })
    Assert-True ($ph.Count -eq 0) 'no placeholder WARN for the SQL REPLACE function or WITH REPLACE'
    Add-Content -LiteralPath (Join-Path $d 'db/050-text.sql') -Value 'DECLARE @Server sysname = N''REPLACE_SERVER'';'
    $r = Invoke-CheckJson $d
    Assert-True (@(Get-Line $r 'placeholders.code' | Where-Object { $_.status -eq 'WARN' }).Count -eq 1) 'a real REPLACE_ placeholder in SQL still warns'

    Write-Output 'SQLite schema files are not SQL Server migrations'
    $d = New-Fixture ''
    New-Item -ItemType Directory -Path (Join-Path $d 'tool') | Out-Null
    Set-Content -LiteralPath (Join-Path $d 'tool/schema.sql') -Encoding UTF8 -Value @('-- Applied once (PRAGMA user_version = 1).', 'CREATE TABLE items (id INTEGER PRIMARY KEY);')
    $r = Invoke-CheckJson $d -Ref 'db'
    Assert-True (-not ((Get-Status $r 'sql.migrations') -contains 'FAIL')) 'a SQLite schema with PRAGMA user_version is not flagged'
    Set-Content -LiteralPath (Join-Path $d 'tool/schema.sql') -Encoding UTF8 -Value @('CREATE TABLE dbo.Items (Id int NOT NULL);')
    $r = Invoke-CheckJson $d -Ref 'db'
    Assert-True ((Get-Status $r 'sql.migrations') -contains 'FAIL') 'a plain CREATE TABLE is still flagged'

    Write-Output 'guarded ALTER TABLE ADD CONSTRAINT is not flagged'
    $d = New-Fixture ''
    New-Item -ItemType Directory -Path (Join-Path $d 'sql2') | Out-Null
    Set-Content -LiteralPath (Join-Path $d 'sql2\060-pk.sql') -Encoding UTF8 -Value @(
        "IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = 'PK_Item')", 'BEGIN', '    BEGIN TRAN;', '    ALTER TABLE dbo.Item DROP CONSTRAINT PK_Old;',
        '    ALTER TABLE dbo.Item ADD CONSTRAINT PK_Item PRIMARY KEY (Id);', '    COMMIT;', 'END', 'GO',
        'ALTER TABLE dbo.Item ADD Note nvarchar(50) NULL;', 'GO')
    $r = Invoke-CheckJson $d -Ref 'db'
    $mw = @(Get-Line $r 'sql.migrations' | Where-Object { $_.file -match '060-pk' })
    Assert-True ($mw.Count -eq 1 -and $mw[0].file -match '060-pk\.sql:9' -and $mw[0].file -notmatch '060-pk\.sql:5') 'only the unguarded column add (line 9) is flagged'

    Write-Output 'thumbprints marked public-pin'
    $d = New-Fixture ''
    $pin = ('cd34' * 10)
    New-Item -ItemType Directory -Path (Join-Path $d 'tools') | Out-Null
    Set-Content -LiteralPath (Join-Path $d 'tools/trust.ps1') -Encoding UTF8 -Value "`$Expected = '$pin'   # signing cert thumbprint"
    $r = Invoke-CheckJson $d -Ref 'db'
    Assert-True ((Get-Status $r 'secrets.thumbprints') -contains 'FAIL') 'baseline: an unmarked thumbprint FAILs'
    Set-Content -LiteralPath (Join-Path $d 'tools/trust.ps1') -Encoding UTF8 -Value "`$Expected = '$pin'   # signing cert thumbprint; public-pin: refuses a swapped .cer"
    Set-Content -LiteralPath (Join-Path $d 'tools/GUIDE.md') -Encoding UTF8 -Value "Expected certificate thumbprint: ``$pin`` <!-- public-pin -->"
    $r = Invoke-CheckJson $d -Ref 'db'
    $t = @(Get-Line $r 'secrets.thumbprints')
    Assert-True ($t.Count -eq 1 -and $t[0].status -eq 'PASS' -and $t[0].message -match '2 line\(s\) marked public-pin' -and $t[0].file -match 'trust\.ps1:1') 'marked lines PASS and are listed'
    Add-Content -LiteralPath (Join-Path $d 'tools/trust.ps1') -Encoding UTF8 -Value "& signtool sign /sha1 $pin file.exe"
    $r = Invoke-CheckJson $d -Ref 'db'
    $t = @(Get-Line $r 'secrets.thumbprints')
    Assert-True ($t.Count -eq 1 -and $t[0].status -eq 'FAIL' -and $t[0].file -match 'trust\.ps1:2' -and $t[0].file -notmatch 'trust\.ps1:1') 'an unmarked line next to a marked one still FAILs'

    Write-Output 'personal owner'
    $d = New-Fixture ''
    $pf = Join-Path $d '.ai/decisions/project-profile.md'
    (Get-Content -LiteralPath $pf) -replace '^\| Owning organization \|.*$', '| Owning organization | Personal | |' -replace '^\| App shape \|.*$', '| App shape | Web | |' | Set-Content -LiteralPath $pf -Encoding UTF8
    $r = Invoke-CheckJson $d
    Assert-True ((Get-Status $r 'profile.org') -contains 'PASS') 'Personal is a valid owner'
    Assert-True ((Get-Status $r 'profile.shape') -contains 'PASS') 'any shape is fine for a personal project, with no exception needed'
    Assert-True (@($r.checks | Where-Object { $_.id -match '^org[ab]\.' }).Count -eq 0) 'no organization-specific checks run for a personal project'
    (Get-Content -LiteralPath $pf) -replace '^\| Owning organization \|.*$', '| Owning organization | Someone else | |' | Set-Content -LiteralPath $pf -Encoding UTF8
    $r = Invoke-CheckJson $d
    Assert-True ((Get-Status $r 'profile.org') -contains 'FAIL') 'an unknown owner still FAILs'

    # A web app in Python: the profile says PHP version None, and there is no PHP file.
    $py = Join-Path ([IO.Path]::GetTempPath()) ('playbook-test-py' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    [void][IO.Directory]::CreateDirectory((Join-Path $py '.ai/decisions')); [void]$script:Temps.Add($py)
    [void][IO.Directory]::CreateDirectory((Join-Path $py 'app'))
    [IO.File]::WriteAllText((Join-Path $py 'app/main.py'), "def main():`n    return 1`n")
    $pyPf = Join-Path $py '.ai/decisions/project-profile.md'
    $rows = (Get-Content -LiteralPath $pf) -replace '^\| Owning organization \|.*$', '| Owning organization | Personal | |' | Where-Object { $_ -notmatch '^\| PHP version \|' }
    @($rows) + '| PHP version | None | Python |' | Set-Content -LiteralPath $pyPf -Encoding UTF8
    $r = Invoke-CheckJson $py
    $p = @(Get-Line $r 'php.version')
    Assert-True ($p.Count -eq 1 -and $p[0].status -eq 'SKIP') 'a web app with PHP version None and no PHP file skips php.version'
    (Get-Content -LiteralPath $pyPf) -replace '^\| PHP version \|.*$', '| PHP version | | |' | Set-Content -LiteralPath $pyPf -Encoding UTF8
    $r = Invoke-CheckJson $py
    Assert-True ((Get-Status $r 'php.version') -contains 'WARN') 'a web app with no PHP version named still WARNs'

    Write-Output 'UI kit'
    $d = New-Fixture ''
    $pf = Join-Path $d '.ai/decisions/project-profile.md'
    $r = Invoke-CheckJson $d
    $k = @(Get-Line $r 'tabler.assets')
    Assert-True ($k.Count -eq 1 -and $k[0].status -eq 'SKIP' -and $k[0].message -match 'shared/ui') 'an older profile''s Desktop UI kit row is still read'
    (Get-Content -LiteralPath $pf) -replace '^\| App shape \|.*$', '| App shape | Web and desktop | |' | Set-Content -LiteralPath $pf -Encoding UTF8
    $r = Invoke-CheckJson $d
    Assert-True ((Get-Status $r 'tabler.assets') -contains 'FAIL') 'an older Desktop UI kit row of shared/ui still leaves the web side on Tabler'
    (Get-Content -LiteralPath $pf) -replace '^\| App shape \|.*$', '| App shape | Desktop | |' | Set-Content -LiteralPath $pf -Encoding UTF8
    (Get-Content -LiteralPath $pf) -replace '^\| Desktop UI kit \|.*$', '| UI kit | Tabler in Tauri | |' | Set-Content -LiteralPath $pf -Encoding UTF8
    $r = Invoke-CheckJson $d
    Assert-True ((Get-Status $r 'tabler.assets') -contains 'FAIL') 'UI kit Tabler without its files FAILs'
    (Get-Content -LiteralPath $pf) -replace '^\| UI kit \|.*$', '| UI kit | shadcn/ui | |' | Set-Content -LiteralPath $pf -Encoding UTF8
    $r = Invoke-CheckJson $d
    $k = @(Get-Line $r 'tabler.assets')
    Assert-True ($k.Count -eq 1 -and $k[0].status -eq 'SKIP' -and $k[0].message -match 'shadcn/ui') 'your own UI kit turns the Tabler checks off and is named'

    Write-Output 'reference folders'
    $d = New-Fixture ''
    $before = Invoke-CheckJson $d
    Assert-True ((Get-Status $before 'sql.migrations') -contains 'FAIL') 'baseline: db/ migrations FAIL'
    $fake = ('ab12' * 10)
    Set-Content -LiteralPath (Join-Path $d 'db/snapshot-note.txt') -Encoding UTF8 -Value "signing cert thumbprint $fake"
    $r = Invoke-CheckJson $d -Ref 'db'
    Assert-True (-not ((Get-Status $r 'sql.migrations') -contains 'FAIL')) 'with -Reference db, migrations in db/ are not checked'
    $rp = @(Get-Line $r 'reference.paths')
    Assert-True ($rp.Count -eq 1 -and $rp[0].status -eq 'PASS' -and $rp[0].message -match 'still scanned for secrets') 'reference.paths line names the folder'
    Assert-True ((Get-Status $r 'secrets.thumbprints') -contains 'FAIL') 'secrets are still scanned inside a reference folder'
    $r2 = Invoke-CheckJson $d -Ref 'db,no-such-folder;../outside'
    $w = @(Get-Line $r2 'reference.paths' | Where-Object { $_.status -eq 'WARN' })
    Assert-True ($w.Count -eq 2) 'a missing folder and a path outside the project each give a WARN'
    Assert-True (-not ((Get-Status $r2 'sql.migrations') -contains 'FAIL')) 'the valid entry still applies'
    Set-Content -LiteralPath (Join-Path $d '.ai/reference-paths.txt') -Encoding UTF8 -Value @('# reference material', 'db   # schema export')
    $r3 = Invoke-CheckJson $d
    Assert-True (-not ((Get-Status $r3 'sql.migrations') -contains 'FAIL') -and @(Get-Line $r3 'reference.paths').Count -eq 1) '.ai/reference-paths.txt works the same as -Reference'
    $planText = (& $Plan -Target $d -Stdout -Reference 'db') -join "`n"
    Assert-True ($planText -notmatch 'sql\.migrations') 'retrofit-plan passes -Reference through'

    Write-Output 'retrofit-plan'
    $d = New-Fixture 'later'
    $md = (& $Plan -Target $d -Stdout) -join "`n"
    Assert-True ($LASTEXITCODE -eq 0) '-Stdout exit code 0'
    Assert-True ($md -match '(?m)^# Retrofit plan: Exception Fixture$') 'title uses the profile project name'
    Assert-True ($md -match '\| 4 \(servers and versions\) \| ACCEPTED \| `php\.version` \|.*\| later: the move to Azure \(exception-php-at-move\.md\) \|') 'ACCEPTED row with later decision'
    Assert-True ($md -match '\| 5 \(database conventions\) \| FAIL \| `sql\.migrations` \|.*standards/server-baseline\.md, "SQL Server".*\|  \|') 'FAIL row with rule and empty Decision'
    $rowsP = @([regex]::Matches($md, '(?m)^\| \d+ \| (\d) ') | ForEach-Object { [int]$_.Groups[1].Value })
    $sorted = @($rowsP | Sort-Object)
    Assert-True (($rowsP -join ',') -eq ($sorted -join ',')) 'rows sorted by priority'
    Assert-True ($md -match '## Next steps') 'has Next steps'
    Assert-True (-not (Test-Path -LiteralPath (Join-Path $d '.ai/decisions/retrofit-plan.md'))) '-Stdout writes no file'
    $out = Join-Path $d 'out/plan.md'
    $null = & $Plan -Target $d -OutFile $out
    Assert-True ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $out)) '-OutFile writes the plan (creating the folder)'
    $null = & $Plan -Target $d -OutFile $out 2>$null
    Assert-True ($LASTEXITCODE -eq 2) 'refuses to overwrite without -Force (exit 2)'
    $null = & $Plan -Target $d -OutFile $out -Force
    Assert-True ($LASTEXITCODE -eq 0) '-Force replaces it'
    $null = & $Plan -Target $d
    Assert-True ($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath (Join-Path $d '.ai/decisions/retrofit-plan.md'))) 'default plan path is .ai\decisions\retrofit-plan.md'
    $null = & $Plan -Target $d -Stdout -OutFile $out 2>$null
    Assert-True ($LASTEXITCODE -eq 1) '-Stdout with -OutFile is refused'
    $null = & $Plan -Target (Join-Path $d 'no-such-folder') -Stdout 2>$null
    Assert-True ($LASTEXITCODE -eq 1) 'missing target is refused'

    Write-Output 'the retrofit plan is not a written reason for a Tauri permission'
    $d = New-Fixture ''
    $cap = Join-Path $d 'src-tauri/capabilities'
    [void][IO.Directory]::CreateDirectory($cap)
    [IO.File]::WriteAllText((Join-Path $cap 'default.json'), '{ "identifier": "default", "permissions": ["core:default", "fixture:allow-everything"] }')
    $null = & $Plan -Target $d
    $r = Invoke-CheckJson $d
    $perm = @(Get-Line $r 'desktop.permissions')
    Assert-True ($perm.Count -eq 1 -and $perm[0].status -eq 'WARN' -and $perm[0].message -match 'fixture:allow-everything') 'desktop.permissions still WARNs after the plan quotes it'

    Write-Output 'add-mcp.ps1'
    if ($PSVersionTable.PSVersion.Major -lt 7) { Write-Output '  skip  needs PowerShell 7 (pwsh)' } else {
    $AddMcp = Join-Path $Scripts 'add-mcp.ps1'
    $d = Join-Path ([IO.Path]::GetTempPath()) ('add-mcp-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($d); [void]$script:Temps.Add($d)
    $f = Join-Path $d '.mcp.json'
    $out = & pwsh -NoProfile -File $AddMcp -Target $d -Bundle infrastructure | Out-String
    $j = Get-Content -LiteralPath $f -Raw | ConvertFrom-Json -AsHashtable
    $keys = @($j.mcpServers.Keys)
    Assert-True ($LASTEXITCODE -eq 0 -and ($keys -join ',') -eq 'microsoft-learn,aws-knowledge,azure-pricing') "infrastructure bundle writes the three file servers ($($keys -join ','))"
    Assert-True ($j.mcpServers['microsoft-learn'].type -eq 'http' -and $j.mcpServers['azure-pricing'].command -eq 'pwsh' -and ($j.mcpServers['azure-pricing'].args -join ' ') -match '--namespace pricing --read-only') 'server entries have the expected shape'
    Assert-True ($out -match 'docker:') 'infrastructure bundle checks the Docker MCP Toolkit'
    $bytes = [IO.File]::ReadAllBytes($f)
    Assert-True (-not ($bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB) -and -not ([Text.Encoding]::UTF8.GetString($bytes) -match "`r")) '.mcp.json has no BOM and LF line endings'
    $before = [IO.File]::ReadAllText($f)
    $out = & pwsh -NoProfile -File $AddMcp -Target $d -Bundle infrastructure | Out-String
    Assert-True ($LASTEXITCODE -eq 0 -and $out -match 'No change' -and [IO.File]::ReadAllText($f) -eq $before) 'running it again changes nothing'

    $j.mcpServers['mine'] = @{ type = 'http'; url = 'https://example.invalid/mcp' }
    [IO.File]::WriteAllText($f, ($j | ConvertTo-Json -Depth 10))
    $out = & pwsh -NoProfile -File $AddMcp -Target $d -Servers aws-pricing -Remove aws-knowledge | Out-String
    $keys = @((Get-Content -LiteralPath $f -Raw | ConvertFrom-Json -AsHashtable).mcpServers.Keys)
    Assert-True ($keys -contains 'mine' -and $keys -contains 'aws-pricing' -and $keys -notcontains 'aws-knowledge') "a server it does not know is kept; add and remove work ($($keys -join ','))"
    Assert-True ($out -match 'aws-pricing is not yet tested') 'an untested server is flagged'

    $before = [IO.File]::ReadAllText($f)
    $null = & pwsh -NoProfile -File $AddMcp -Target $d -Servers 'microsoft-learn,nope'
    Assert-True ($LASTEXITCODE -eq 2 -and [IO.File]::ReadAllText($f) -eq $before) 'an unknown server exits 2 and leaves the file alone'

    $d2 = Join-Path ([IO.Path]::GetTempPath()) ('add-mcp-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($d2); [void]$script:Temps.Add($d2)
    $null = & pwsh -NoProfile -File $AddMcp -Target $d2 -Servers 'microsoft-learn,azure-pricing'
    $keys = @((Get-Content -LiteralPath (Join-Path $d2 '.mcp.json') -Raw | ConvertFrom-Json -AsHashtable).mcpServers.Keys)
    Assert-True (($keys -join ',') -eq 'microsoft-learn,azure-pricing') 'a comma list in one argument picks each server'
    }

    Write-Output 'security-scan.ps1'
    $Scan = Join-Path (Split-Path -Parent $Scripts) 'tools/security-scan.ps1'
    $null = & docker info --format '{{.ServerVersion}}' 2>&1
    if ($PSVersionTable.PSVersion.Major -lt 7 -or $LASTEXITCODE -ne 0) { Write-Output '  skip  needs PowerShell 7 and Docker running' } else {
    # A throwaway repo with one problem of each kind. The fake token is built here, so no file in the playbook holds one.
    $d = Join-Path ([IO.Path]::GetTempPath()) ('sec-scan-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($d); [void]$script:Temps.Add($d)
    $chars = [char[]]'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'
    $token = 'ghp_' + -join (1..36 | ForEach-Object { $chars[(Get-Random -Maximum $chars.Length)] })
    [IO.File]::WriteAllText((Join-Path $d 'config.js'), "module.exports = { token: '$token' };`n")
    [IO.File]::WriteAllText((Join-Path $d 'run.php'), "<?php`nexec(`$_GET['cmd']);`n")
    [IO.File]::WriteAllText((Join-Path $d 'package-lock.json'), '{"name":"t","version":"1.0.0","lockfileVersion":3,"requires":true,"packages":{"":{"name":"t","version":"1.0.0","dependencies":{"lodash":"4.17.15"}},"node_modules/lodash":{"version":"4.17.15"}}}')
    git -C $d init -q -b main; git -C $d -c user.name=t -c user.email=t@example.invalid add -A; git -C $d -c user.name=t -c user.email=t@example.invalid commit -q -m fixture
    $outA = Join-Path $d.TrimEnd('\','/') '..' | Join-Path -ChildPath ('sec-out-' + [guid]::NewGuid().ToString('N')); [void]$script:Temps.Add($outA)

    $out = & pwsh -NoProfile -File $Scan -Path $d -OutDir $outA | Out-String
    Assert-True ($LASTEXITCODE -eq 1) "a repo with a secret, a vulnerable package and exec() fails (exit $LASTEXITCODE)"
    Assert-True ($out -match 'secrets\s+FAIL' -and $out -match 'deps\s+FAIL' -and $out -match 'code\s+FAIL') 'all three scans report FAIL'
    Assert-True ($out -notmatch [regex]::Escape($token)) 'the secret is not printed'

    # Accept everything that was found, from the scan's own reports.
    $acc = New-Object System.Collections.ArrayList
    $base = @{ reason = 'test fixture'; approvedBy = 'test'; approvedOn = $script:Approved; reviewBy = $script:Review }
    foreach ($f in @(Get-Content (Join-Path $outA 'gitleaks.json') -Raw | ConvertFrom-Json)) { [void]$acc.Add($base + @{ tool = 'gitleaks'; id = $f.RuleID; file = $f.File }) }
    foreach ($f in @((Get-Content (Join-Path $outA 'semgrep.json') -Raw | ConvertFrom-Json).results)) { [void]$acc.Add($base + @{ tool = 'semgrep'; id = ($f.check_id -replace '^.*\.', ''); file = $f.path }) }
    foreach ($res in @((Get-Content (Join-Path $outA 'osv-scanner.json') -Raw | ConvertFrom-Json).results)) { foreach ($p in @($res.packages)) { foreach ($g in @($p.groups)) { [void]$acc.Add($base + @{ tool = 'osv'; id = $g.ids[0]; package = $p.package.name }) } } }
    $seen = @{}; $acc = @($acc | Where-Object { $k = "$($_.tool)|$($_.id)|$($_.file)|$($_.package)"; if ($seen[$k]) { $false } else { $seen[$k] = 1; $true } })
    $accFile = Join-Path $d '.security-accepted.json'
    [IO.File]::WriteAllText($accFile, (@{ accepted = $acc } | ConvertTo-Json -Depth 5))
    $out = & pwsh -NoProfile -File $Scan -Path $d -OutDir (Join-Path $outA 'b') | Out-String
    Assert-True ($LASTEXITCODE -eq 0 -and $out -notmatch '  warn  ') "every finding accepted with a reason passes (exit $LASTEXITCODE)"

    $j = Get-Content $accFile -Raw | ConvertFrom-Json
    foreach ($e in $j.accepted) { if ($e.tool -eq 'osv') { $e.reviewBy = (Get-Date).AddDays(-1).ToString('yyyy-MM-dd') } }
    $j.accepted += [pscustomobject]($base + @{ tool = 'osv'; id = 'GHSA-0000-0000-0000'; package = 'nothing' })
    [IO.File]::WriteAllText($accFile, ($j | ConvertTo-Json -Depth 5))
    $out = & pwsh -NoProfile -File $Scan -Path $d -Only deps -OutDir (Join-Path $outA 'c') | Out-String
    Assert-True ($LASTEXITCODE -eq 1 -and $out -match 'passed its review date') 'an entry past its review date accepts nothing'
    Assert-True ($out -match 'GHSA-0000-0000-0000\) matched nothing') 'an entry that matches nothing is reported'

    $null = & pwsh -NoProfile -File $Scan -Path $d -Only nonsense
    Assert-True ($LASTEXITCODE -eq 2) 'an unknown scan name exits 2'

    # A worktree's .git is a pointer the container cannot follow; the scan once passed it as "0 secrets".
    Remove-Item -LiteralPath $accFile -Force
    $wt = Join-Path ([IO.Path]::GetTempPath()) ('sec-wt-' + [guid]::NewGuid().ToString('N')); [void]$script:Temps.Add($wt)
    git -C $d worktree add -q -b wt-test $wt 2>$null
    $out = & pwsh -NoProfile -File $Scan -Path $wt -Only secrets -OutDir (Join-Path $outA 'd') | Out-String
    Assert-True ($LASTEXITCODE -eq 1 -and $out -match 'secrets\s+FAIL\s+\d+ secret\(s\) in [1-9]\d* commits') 'a worktree is scanned with its real history, not passed as empty'

    $plain = Join-Path ([IO.Path]::GetTempPath()) ('sec-plain-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($plain); [void]$script:Temps.Add($plain)
    $null = & pwsh -NoProfile -File $Scan -Path $plain -Only secrets
    Assert-True ($LASTEXITCODE -eq 2) 'a folder that is not a git repository exits 2'

    # A shallow clone holds only the newest commit, so a secret removed earlier would be missed.
    git -C $d -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m second
    $sh = Join-Path ([IO.Path]::GetTempPath()) ('sec-shallow-' + [guid]::NewGuid().ToString('N')); [void]$script:Temps.Add($sh)
    git clone -q --depth 1 ([Uri]$d).AbsoluteUri $sh 2>$null
    $out = & pwsh -NoProfile -File $Scan -Path $sh -Only secrets | Out-String
    Assert-True ($LASTEXITCODE -eq 2 -and $out -match 'shallow clone') 'a shallow clone exits 2'

    $env:DOCKER_HOST = 'tcp://scan-test.invalid:2375'
    try { $out = & pwsh -NoProfile -File $Scan -Path $d -Only secrets | Out-String; $code = $LASTEXITCODE } finally { $env:DOCKER_HOST = $null }
    Assert-True ($code -eq 2) "Docker on another machine exits 2 (exit $code)"

    $oldPath = $env:PATH
    $env:PATH = ($env:PATH -split [IO.Path]::PathSeparator | Where-Object { $_ -and -not (Get-ChildItem -LiteralPath $_ -Filter 'gitleaks*' -ErrorAction SilentlyContinue) }) -join [IO.Path]::PathSeparator
    try { $out = & pwsh -NoProfile -File $Scan -Path $d -Only secrets -Native | Out-String; $code = $LASTEXITCODE } finally { $env:PATH = $oldPath }
    Assert-True ($code -eq 2 -and $out -match 'gitleaks is not on PATH') '-Native without the scanner exits 2'
    }

    Write-Output 'security-scan.ps1, sql part'
    $Scan = Join-Path (Split-Path -Parent $Scripts) 'tools/security-scan.ps1'
    $Probe = Join-Path (Split-Path -Parent $Scripts) 'tools/security-probe.ps1'
    if ($PSVersionTable.PSVersion.Major -lt 7) { Write-Output '  skip  needs PowerShell 7' } else {
    $d = Join-Path ([IO.Path]::GetTempPath()) ('sec-sql-' + [guid]::NewGuid().ToString('N'))
    foreach ($sub in 'db', 'web', 'vendor/lib') { [void][IO.Directory]::CreateDirectory((Join-Path $d $sub)) }
    [void]$script:Temps.Add($d)
    $good = @(
        'CREATE PROCEDURE dbo.sorted @id INT, @col SYSNAME AS'
        'BEGIN'
        "  DECLARE @sql NVARCHAR(MAX) = N'SELECT * FROM dbo.people WHERE id = @id ORDER BY ' + QUOTENAME(@col);"
        "  SET @sql = @sql + N' OPTION (RECOMPILE)';"
        "  EXEC sp_executesql @sql, N'@id INT', @id = @id;"
        '  EXEC dbo.other @id;'
        '  -- EXEC(@sql) in a comment is not code'
        'END'
        'GRANT EXECUTE ON SCHEMA::dbo TO app_login;'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $d 'db/good.sql'), $good)
    [IO.File]::WriteAllText((Join-Path $d 'web/good.php'), "<?php`n`$r = sqlsrv_query(`$conn, '{CALL dbo.search(?, ?)}', [`$name, `$col]);`n")
    [IO.File]::WriteAllText((Join-Path $d 'vendor/lib/skip.sql'), 'EXEC(@x);')
    git -C $d init -q -b main; git -C $d add -A
    $out = & pwsh -NoProfile -File $Scan -Path $d -Only sql | Out-String
    Assert-True ($LASTEXITCODE -eq 0 -and $out -match 'sql\s+ok\s+0 failing, 1 to check by hand') "parameters, QUOTENAME() and EXECUTE-only grants pass; sp_executesql is reported (exit $LASTEXITCODE)"
    Assert-True ($out -notmatch 'vendor/') 'vendor folders are not checked'

    $bad = @(
        'CREATE PROCEDURE dbo.search @name NVARCHAR(100) AS'
        "  DECLARE @sql NVARCHAR(MAX) = N'SELECT * FROM dbo.people WHERE name = ''' + @name + N'''';"
        '  EXEC(@sql);'
        "  EXEC sp_executesql N'SELECT * FROM t WHERE a = ' + @name;"
        "EXEC xp_cmdshell 'dir';"
        'ALTER ROLE db_owner ADD MEMBER app_login;'
        'GRANT SELECT ON dbo.people TO app_login;'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $d 'db/bad.sql'), $bad)
    [IO.File]::WriteAllText((Join-Path $d 'web/bad.php'), "<?php`n`$r = sqlsrv_query(`$conn, ""SELECT * FROM t WHERE id = "" . `$_GET['id']);`n")
    [IO.File]::WriteAllText((Join-Path $d 'web/bad.py'), "cur.execute(f""SELECT * FROM t WHERE id = {i}"")`ncur.execute(""SELECT * FROM t WHERE id = %s"", (i,))`n")
    git -C $d add -A
    $out = & pwsh -NoProfile -File $Scan -Path $d -Only sql | Out-String
    Assert-True ($LASTEXITCODE -eq 1) "dynamic SQL built from a value fails (exit $LASTEXITCODE)"
    foreach ($id in 'dynamic-sql-concat  db/bad.sql:2', 'exec-dynamic  db/bad.sql:3', 'dynamic-sql-concat  db/bad.sql:4', 'xp-cmdshell  db/bad.sql:5', 'grant-high-privilege  db/bad.sql:6', 'grant-table  db/bad.sql:7', 'sql-concat-php  web/bad.php:2', 'sql-concat-py  web/bad.py:1') {
        Assert-True ($out.Contains($id)) "reports $id"
    }
    Assert-True ($out -notmatch 'web/bad.py:2') 'a Python query with placeholders passes'

    $acc = @('dynamic-sql-concat', 'exec-dynamic', 'xp-cmdshell', 'grant-high-privilege', 'sql-concat-php', 'sql-concat-py') | ForEach-Object { @{ tool = 'sql'; id = $_; reason = 'test fixture'; approvedBy = 'test'; approvedOn = $script:Approved; reviewBy = $script:Review } }
    [IO.File]::WriteAllText((Join-Path $d '.security-accepted.json'), (@{ accepted = $acc } | ConvertTo-Json -Depth 5))
    $out = & pwsh -NoProfile -File $Scan -Path $d -Only sql | Out-String
    Assert-True ($LASTEXITCODE -eq 0 -and $out -match '\d+ accepted') "accepted sql findings pass (exit $LASTEXITCODE)"

    $pinned = $true
    foreach ($f in $Scan, $Probe) {
        foreach ($m in [regex]::Matches([IO.File]::ReadAllText($f), "(?m)^\s+\w+\s+= '([^']+/[^']+)'")) { if ($m.Groups[1].Value -notmatch ':[\w.\-]+@sha256:[0-9a-f]{64}$') { $pinned = $false; Write-Output "    not pinned by digest: $($m.Groups[1].Value)" } }
    }
    Assert-True $pinned 'every scanner image is pinned by tag and digest'

    Write-Output 'security-probe.ps1'
    $null = & pwsh -NoProfile -File $Probe -Target 'https://example.com'
    Assert-True ($LASTEXITCODE -eq 2) 'a target that is not localhost is refused without -Network'
    $null = & pwsh -NoProfile -File $Probe -Target 'ftp://localhost/'
    Assert-True ($LASTEXITCODE -eq 2) 'a target that is not http or https is refused'
    $null = & pwsh -NoProfile -File $Probe -Target 'http://localhost:8080' -Only 'api'
    Assert-True ($LASTEXITCODE -eq 2) 'the api part without -ApiSpec exits 2'

    $null = & docker info --format '{{.ServerVersion}}' 2>&1
    if ($LASTEXITCODE -ne 0) { Write-Output '  skip  the rest needs Docker running' } else {
    # A tiny app with an unsafe cookie and a database error page, run with the Python inside the ZAP image.
    $zapImage = ([regex]::Match([IO.File]::ReadAllText($Probe), "zap\s+= '([^']+)'")).Groups[1].Value
    $app = Join-Path ([IO.Path]::GetTempPath()) ('probe-app-' + [guid]::NewGuid().ToString('N'))
    [void][IO.Directory]::CreateDirectory($app); [void]$script:Temps.Add($app)
    $py = @(
        'from http.server import BaseHTTPRequestHandler, HTTPServer'
        'from urllib.parse import unquote'
        'class H(BaseHTTPRequestHandler):'
        '    def do_GET(s):'
        '        p = unquote(s.path)'
        '        if p.startswith("/item") and "''" in p: code, body = 500, "SQLSTATE[42000]: [Microsoft][ODBC Driver 18 for SQL Server]Incorrect syntax"'
        '        elif p in ("/", "/item"): code, body = 200, "<html><body><a href=\"/item\">item</a></body></html>"'
        '        else: code, body = 404, "not found"'
        '        s.send_response(code); s.send_header("Content-Type", "text/html")'
        '        if code == 200: s.send_header("Set-Cookie", "sid=abc; Path=/")'
        '        s.end_headers(); s.wfile.write(body.encode())'
        '    def log_message(s, *a): pass'
        'HTTPServer(("0.0.0.0", 8000), H).serve_forever()'
    ) -join "`n"
    [IO.File]::WriteAllText((Join-Path $app 'app.py'), $py)
    $net = 'probe-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8)
    $name = 'probe-app-' + $net.Substring(11)
    try {
        $null = & docker network create $net 2>&1
        $null = & docker run -d --name $name --network $net -v "${app}:/app:ro" --entrypoint python3 $zapImage /app/app.py 2>&1
        foreach ($i in 1..20) { $null = & docker exec $name python3 -c "import urllib.request; urllib.request.urlopen('http://localhost:8000/')" 2>&1; if ($LASTEXITCODE -eq 0) { break }; Start-Sleep -Milliseconds 500 }

        $null = & pwsh -NoProfile -File $Probe -Target 'http://example.com' -Network $net -Only checks
        Assert-True ($LASTEXITCODE -eq 2) 'a host that is not a container on the network is refused'

        $repo = Join-Path $app 'repo'; [void][IO.Directory]::CreateDirectory($repo)
        $out = & pwsh -NoProfile -File $Probe -Target "http://${name}:8000" -Network $net -Paths '/item' -Path $repo -OutDir (Join-Path $app 'out1') | Out-String
        Assert-True ($LASTEXITCODE -eq 1) "a database error page and a bare cookie fail (exit $LASTEXITCODE)"
        Assert-True ($out -match 'error-leak-sql\s+/item \(quote') 'the database error after a quote is reported'
        Assert-True ($out -match 'cookie-httponly\s+cookie sid' -and $out -match 'cookie-samesite\s+cookie sid') 'the cookie without HttpOnly and SameSite is reported'
        Assert-True ($out -match 'passive\s+(FAIL|ok)\s+\d+ high or medium') 'the ZAP baseline ran and was read'
        Assert-True (Test-Path (Join-Path $app 'out1/zap-passive.json')) 'the ZAP report is written to the report folder'

        $acc = @(
            @{ tool = 'probe'; id = 'error-leak-sql'; file = '/item' }
            @{ tool = 'probe'; id = 'cookie-httponly'; file = 'sid' }
            @{ tool = 'probe'; id = 'cookie-samesite'; file = 'sid' }
        ) | ForEach-Object { $_ + @{ reason = 'test fixture'; approvedBy = 'test'; approvedOn = $script:Approved; reviewBy = $script:Review } }
        [IO.File]::WriteAllText((Join-Path $repo '.security-accepted.json'), (@{ accepted = $acc } | ConvertTo-Json -Depth 5))
        $out = & pwsh -NoProfile -File $Probe -Target "http://${name}:8000" -Network $net -Paths '/item' -Only checks -Path $repo -OutDir (Join-Path $app 'out2') | Out-String
        Assert-True ($LASTEXITCODE -eq 0 -and $out -match 'checks\s+ok' -and $out -notmatch '  warn  ') "accepted probe findings pass (exit $LASTEXITCODE)"
    } finally {
        $null = & docker rm -f $name 2>&1
        $null = & docker network rm $net 2>&1
    }
    }
    }

    Write-Output 'organization playbook (org/)'
    if ($PSVersionTable.PSVersion.Major -lt 7) { Write-Output '  skip  needs PowerShell 7' } else {
    # A throwaway base repository made from this working tree, so uncommitted changes are tested too, then an
    # organization playbook made from it by new-org-playbook.ps1.
    $tb = Join-Path ([IO.Path]::GetTempPath()) ('org-test-' + [guid]::NewGuid().ToString('N'))
    [void]$script:Temps.Add($tb)
    $baseRepo = Join-Path $tb 'base'
    $pbRoot = Split-Path -Parent $Scripts
    foreach ($rel in (& git -C $pbRoot ls-files --cached --others --exclude-standard)) {
        $src = Join-Path $pbRoot $rel
        if (-not (Test-Path -LiteralPath $src -PathType Leaf) -or $rel -match '^org/') { continue }
        $dst = Join-Path $baseRepo $rel
        [void][IO.Directory]::CreateDirectory((Split-Path -Parent $dst))
        [IO.File]::Copy($src, $dst, $true)
    }
    $gitId = @('-c', 'user.name=t', '-c', 'user.email=t@example.invalid')
    git -C $baseRepo init -q -b main; git -C $baseRepo add -A; git -C $baseRepo @gitId commit -q -m base
    $orgPb = Join-Path $tb 'ai-playbook-acme'
    $env:PLAYBOOK_IGNORE_ORG = '0'
    try {
        $out = & pwsh -NoProfile -File (Join-Path $baseRepo 'scripts/new-org-playbook.ps1') -Id acme -Name 'Acme Schools' -Path $orgPb | Out-String
        Assert-True ($LASTEXITCODE -eq 0 -and (Test-Path (Join-Path $orgPb 'org/org.json'))) "new-org-playbook.ps1 makes the playbook (exit $LASTEXITCODE)"
        $oj = Get-Content (Join-Path $orgPb 'org/org.json') -Raw | ConvertFrom-Json
        Assert-True ($oj.id -eq 'acme' -and $oj.name -eq 'Acme Schools' -and 'Acme Schools' -match $oj.profileMatch) 'org.json has the id, the name and a pattern that matches the name'
        Assert-True ((& git -C $orgPb remote get-url upstream) -eq $baseRepo) 'the base is the upstream remote'
        Assert-True ((Get-Content (Join-Path $orgPb 'org/checks.ps1') -Raw) -match "'acme\.roles'") 'check ids carry the organization id'
        $null = & pwsh -NoProfile -File (Join-Path $baseRepo 'scripts/new-org-playbook.ps1') -Id 'Bad Id' -Name x -Path (Join-Path $tb 'bad')
        Assert-True ($LASTEXITCODE -eq 1) 'an id that is not lower-case letters and digits is refused'

        # Sync: the organization's standards replace the examples, and the project records its playbook.
        $proj = Join-Path $tb 'proj'
        [void][IO.Directory]::CreateDirectory((Join-Path $proj '.ai/standards'))
        [IO.File]::WriteAllText((Join-Path $proj '.ai/standards/org-a.md'), 'left from an earlier sync')
        $null = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/sync-playbook.ps1') -Target $proj
        $std = @(Get-ChildItem (Join-Path $proj '.ai/standards') | ForEach-Object Name | Sort-Object)
        Assert-True (($std -join ',') -eq 'org.md,README.md,versions.json') "a project gets only the organization's standards ($($std -join ', '))"
        Assert-True ((Get-Content (Join-Path $proj '.ai/PLAYBOOK_NAME')) -eq 'ai-playbook-acme') 'the project records which playbook it follows'
        Assert-True (-not (Test-Path (Join-Path $proj '.ai/templates/org'))) 'the starter kit is not copied into projects'

        # check-standard: the profile must name this organization; its own checks run; the examples' do not.
        [void][IO.Directory]::CreateDirectory((Join-Path $proj '.ai/decisions'))
        $pf = Join-Path $proj '.ai/decisions/project-profile.md'
        $rows = @{ 'Project name' = 'Trial'; 'What it does \(one sentence\)' = 'Tests'; 'Owning organization' = 'Acme Schools'; 'App shape' = 'Web'; 'Who uses it' = 'Staff'; 'Protected or public' = 'Protected'; 'Roles' = 'REPLACE' }
        $lines = Get-Content (Join-Path $orgPb 'templates/project-profile.md')
        foreach ($k in $rows.Keys) { $lines = $lines -replace "^\| $k \|[^|]*\|", "| $($k.Replace('\','')) | $($rows[$k]) |" }
        $lines | Set-Content -LiteralPath $pf
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        $st = { param($id) @($j.checks | Where-Object { $_.id -eq $id } | ForEach-Object status) }
        Assert-True ((& $st 'profile.org') -contains 'PASS') 'a profile naming the organization passes profile.org'
        Assert-True ((& $st 'acme.roles') -contains 'WARN') 'org/checks.ps1 runs (acme.roles)'
        Assert-True (@($j.checks | Where-Object { $_.id -match '^org[ab]\.' }).Count -eq 0) "the example organizations' checks do not run"
        # A fixed default in the organization's profile template is a valid answer, not a placeholder.
        [void][IO.Directory]::CreateDirectory((Join-Path $orgPb 'org/templates'))
        $tl = (Get-Content (Join-Path $orgPb 'templates/project-profile.md')) -replace '^\| Server OS \|[^|]*\|', '| Server OS | Ubuntu 24.04 |'
        $tl | Set-Content -LiteralPath (Join-Path $orgPb 'org/templates/project-profile.md')
        (Get-Content -LiteralPath $pf) -replace '^\| Server OS \|[^|]*\|', '| Server OS | Ubuntu 24.04 |' | Set-Content -LiteralPath $pf
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        Assert-True (@($j.checks | Where-Object { $_.id -eq 'profile.placeholder' -and $_.message -match 'Server OS' }).Count -eq 0) 'a fixed default from the organization template is not a placeholder'
        (Get-Content -LiteralPath $pf) -replace '^\| Server OS \|[^|]*\|', '| Server OS | Ubuntu 24.04 / Oracle Linux 9 |' | Set-Content -LiteralPath $pf
        Remove-Item -LiteralPath (Join-Path $orgPb 'org/templates') -Recurse -Force
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        Assert-True (@($j.checks | Where-Object { $_.id -eq 'profile.placeholder' -and $_.status -eq 'FAIL' -and $_.message -match 'Server OS' }).Count -eq 1) 'a list of options copied from the template is still a placeholder'
        $plan = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/retrofit-plan.ps1') -Target $proj -Stdout | Out-String
        Assert-True ($plan -match 'acme\.roles[^\n]*standards/org\.md') 'retrofit-plan uses org/retrofit.json for the organization''s check ids'
        (Get-Content -LiteralPath $pf) -replace '^\| Owning organization \|[^|]*\|', '| Owning organization | Org A |' | Set-Content -LiteralPath $pf
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        Assert-True ((& $st 'profile.org') -contains 'FAIL') 'a profile naming another organization fails profile.org'

        # "database": "postgresql" in org.json: prepared statements in place of stored procedures.
        (Get-Content -LiteralPath $pf) -replace '^\| Owning organization \|[^|]*\|', '| Owning organization | Acme Schools |' | Set-Content -LiteralPath $pf
        [void][IO.Directory]::CreateDirectory((Join-Path $proj 'api'))
        [void][IO.Directory]::CreateDirectory((Join-Path $proj 'migrations'))
        [IO.File]::WriteAllText((Join-Path $proj 'api/good.php'), @'
<?php
$s = $db->prepare("SELECT id FROM accounts WHERE id = ? AND kind = :kind");
$t = $db->prepare('SELECT id FROM accounts WHERE id = $1');
'@)
        [IO.File]::WriteAllText((Join-Path $proj 'migrations/001_init.sql'), "CREATE TABLE IF NOT EXISTS accounts (id int);`nCREATE OR REPLACE FUNCTION purge_accounts() RETURNS void AS `$`$ DELETE FROM accounts `$`$ LANGUAGE sql;`n")
        $ojPath = Join-Path $orgPb 'org/org.json'
        $ojText = [IO.File]::ReadAllText($ojPath)
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        Assert-True ((& $st 'sql.php-procs-only') -contains 'FAIL' -and (& $st 'sql.php-prepared').Count -eq 0) 'by default (SQL Server) a prepared query still fails sql.php-procs-only'
        $pg = $ojText | ConvertFrom-Json
        $pg | Add-Member -NotePropertyName database -NotePropertyValue 'postgresql'
        [IO.File]::WriteAllText($ojPath, ($pg | ConvertTo-Json -Depth 10))
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        Assert-True ((& $st 'sql.php-prepared') -contains 'PASS' -and (& $st 'sql.php-procs-only').Count -eq 0) 'PostgreSQL: prepared statements pass, and the stored-procedure check does not run'
        Assert-True ((& $st 'sql.migrations') -contains 'PASS') 'PostgreSQL: IF NOT EXISTS and CREATE OR REPLACE make migrations safe to run twice'
        [IO.File]::WriteAllText((Join-Path $proj 'api/bad.php'), @'
<?php
$r = $db->query("SELECT * FROM accounts WHERE name = '$name'");
$q = $db->prepare('SELECT * FROM accounts WHERE id = ' . $id);
$n = 'Delete failed: ' . $e->getMessage();
'@)
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        $hit = @($j.checks | Where-Object { $_.id -eq 'sql.php-prepared' })
        Assert-True ($hit.status -contains 'WARN' -and $hit.status -notcontains 'FAIL' -and $hit[0].file -match 'bad\.php:2' -and $hit[0].file -match 'bad\.php:3' -and $hit[0].file -notmatch 'bad\.php:4|good\.php') 'PostgreSQL: a variable in SQL is a WARN; message text is not SQL'
        [IO.File]::WriteAllText((Join-Path $proj 'api/worse.php'), "<?php`n`$db->exec(`"DELETE FROM accounts WHERE id = {`$_GET['id']}`");`n")
        $j = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/check-standard.ps1') -Target $proj -Json | ConvertFrom-Json
        $hit = @($j.checks | Where-Object { $_.id -eq 'sql.php-prepared' -and $_.status -eq 'FAIL' })
        Assert-True ($hit.Count -eq 1 -and $hit[0].file -match 'worse\.php:2') 'PostgreSQL: a request value in SQL fails sql.php-prepared'
        [IO.File]::WriteAllText($ojPath, $ojText)
        Remove-Item -LiteralPath (Join-Path $proj 'api'), (Join-Path $proj 'migrations') -Recurse -Force

        # update-from-base: a base change arrives on a branch; a base file edited here conflicts and changes nothing.
        [IO.File]::WriteAllText((Join-Path $baseRepo 'NEW-IN-BASE.md'), 'new')
        git -C $baseRepo add -A; git -C $baseRepo @gitId commit -q -m 'base change'
        $out = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/update-from-base.ps1') -Branch upd1 | Out-String
        Assert-True ($LASTEXITCODE -eq 0 -and (git -C $orgPb rev-parse --abbrev-ref HEAD) -eq 'upd1' -and (Test-Path (Join-Path $orgPb 'NEW-IN-BASE.md'))) "a base change is merged on a new branch (exit $LASTEXITCODE)"
        git -C $orgPb switch -q main
        [IO.File]::WriteAllText((Join-Path $orgPb 'AGENTS.md'), 'edited in the organization playbook')
        git -C $orgPb add -A; git -C $orgPb @gitId commit -q -m 'edit a base file'
        [IO.File]::WriteAllText((Join-Path $baseRepo 'AGENTS.md'), 'edited in the base')
        git -C $baseRepo add -A; git -C $baseRepo @gitId commit -q -m 'base edits the same file'
        $out = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/update-from-base.ps1') -Branch upd2 | Out-String
        Assert-True ($LASTEXITCODE -eq 1 -and $out -match 'conflicts in: AGENTS\.md' -and (git -C $orgPb rev-parse --abbrev-ref HEAD) -eq 'main' -and -not (git -C $orgPb status --porcelain)) 'a conflict is reported and changes nothing'
        # install.ps1: each organization playbook adds its own block to the global CLAUDE.md, and keeps the others.
        $cd = Join-Path $tb 'claude-home'
        [void][IO.Directory]::CreateDirectory((Join-Path $orgPb 'org/home'))
        [IO.File]::WriteAllText((Join-Path $orgPb 'org/home/CLAUDE.md'), '- Acme apps: follow the Acme standard.')
        [void][IO.Directory]::CreateDirectory($cd)
        # An organization installer never replaces a CLAUDE.md or command that someone has made their own.
        [IO.File]::WriteAllText((Join-Path $cd 'CLAUDE.md'), "# My own rules`n- keep me`n`n<!-- org:zeta start -->`n- Zeta apps.`n<!-- org:zeta end -->`n")
        [void][IO.Directory]::CreateDirectory((Join-Path $cd 'commands'))
        [IO.File]::WriteAllText((Join-Path $cd 'commands/new-project.md'), 'my command')
        $null = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/install.ps1') -Force -ClaudeDir $cd 2>&1
        $g = [IO.File]::ReadAllText((Join-Path $cd 'CLAUDE.md'))
        Assert-True ($g -match '^# My own rules\r?\n- keep me' -and $g -notmatch 'Your global Claude Code instructions') "install.ps1 of an organization keeps the personal part of CLAUDE.md"
        Assert-True ($g -match '<!-- org:acme start -->\s*- Acme apps' -and $g -match '<!-- org:zeta start -->') "install.ps1 adds the organization's block and keeps another organization's"
        Assert-True ([IO.File]::ReadAllText((Join-Path $cd 'commands/new-project.md')) -eq 'my command') 'install.ps1 of an organization keeps a personal command'
        $null = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/install.ps1') -Force -ReplaceBase -ClaudeDir $cd 2>&1
        $g = [IO.File]::ReadAllText((Join-Path $cd 'CLAUDE.md'))
        Assert-True ($g -notmatch 'keep me' -and $g -match '<!-- org:zeta start -->' -and [IO.File]::ReadAllText((Join-Path $cd 'commands/new-project.md')) -ne 'my command') '-ReplaceBase replaces the personal part and the commands'
        $null = & pwsh -NoProfile -File (Join-Path $baseRepo 'scripts/install.ps1') -Force -ClaudeDir $cd 2>&1
        $g2 = [IO.File]::ReadAllText((Join-Path $cd 'CLAUDE.md'))
        Assert-True ($g2 -match '<!-- org:acme start -->' -and $g2 -match '<!-- org:zeta start -->') 'installing the base keeps every organization block'
        $out = & pwsh -NoProfile -File (Join-Path $orgPb 'scripts/install.ps1') -Force -ClaudeDir $cd 2>&1 | Out-String
        Assert-True ($out -match 'same\s+CLAUDE\.md') 'installing again changes nothing'
    } finally {
        $env:PLAYBOOK_IGNORE_ORG = '1'
    }
    }

    Write-Output 'text files'
    # A control character in a script is almost always an editing accident (a lost backslash) and changes what runs.
    $bad = @()
    foreach ($rel in (& git -C (Split-Path -Parent $Scripts) ls-files --cached --others --exclude-standard)) {
        if ($rel -notmatch '\.(ps1|sh|js|mjs|md|json|ya?ml)$' -or $rel -match '(^|/)node_modules/') { continue }
        $f = Join-Path (Split-Path -Parent $Scripts) $rel
        if ((Test-Path -LiteralPath $f -PathType Leaf) -and [IO.File]::ReadAllText($f) -match '[\x00-\x08\x0B\x0E-\x1F]') { $bad += $rel }
    }
    Assert-True ($bad.Count -eq 0) "no control characters in scripts or docs$(if ($bad.Count) { ': ' + ($bad -join ', ') })"

    # An organization playbook's own tests.
    $orgTests = Join-Path (Split-Path -Parent $Scripts) 'org/tests/run-tests.ps1'
    if (Test-Path -LiteralPath $orgTests) {
        Write-Output 'org/tests/run-tests.ps1'
        $env:PLAYBOOK_IGNORE_ORG = '0'
        & pwsh -NoProfile -File $orgTests
        Assert-True ($LASTEXITCODE -eq 0) "the organization's own tests pass (exit $LASTEXITCODE)"
        $env:PLAYBOOK_IGNORE_ORG = '1'
    }

    if ($Templates) {
        $github = Join-Path $HOME 'github'
        foreach ($t in (Join-Path $github 'orga-desktop-template'), (Join-Path $github 'orga-web-desktop-template')) {
            Write-Output "template repository $t"
            if (-not (Test-Path -LiteralPath $t -PathType Container)) { Write-Output '  skip  not on this PC'; continue }
            $r = Invoke-CheckJson $t -Tpl
            Assert-True ($r.counts.FAIL -eq 0 -and $r.counts.ACCEPTED -eq 0) ("0 FAIL, 0 ACCEPTED ({0} pass, {1} warn, {2} fail, {3} skip)" -f $r.counts.PASS, $r.counts.WARN, $r.counts.FAIL, $r.counts.SKIP)
        }
    }
} finally {
    $env:PLAYBOOK_IGNORE_ORG = $IgnoreOrgBefore
    foreach ($t in $script:Temps) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output ''
Write-Output ("{0} passed, {1} failed" -f $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
