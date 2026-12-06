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

    Write-Output 'UI kit'
    $d = New-Fixture ''
    $pf = Join-Path $d '.ai/decisions/project-profile.md'
    $r = Invoke-CheckJson $d
    $k = @(Get-Line $r 'tabler.assets')
    Assert-True ($k.Count -eq 1 -and $k[0].status -eq 'SKIP' -and $k[0].message -match 'shared/ui') 'an older profile''s Desktop UI kit row is still read'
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
    foreach ($t in $script:Temps) { Remove-Item -LiteralPath $t -Recurse -Force -ErrorAction SilentlyContinue }
}

Write-Output ''
Write-Output ("{0} passed, {1} failed" -f $script:Passed, $script:Failed)
if ($script:Failed -gt 0) { exit 1 }
exit 0
