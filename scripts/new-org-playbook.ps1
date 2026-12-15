# Usage: pwsh ~/github/ai-playbook/scripts/new-org-playbook.ps1 -Id <id> -Name <name> [-Path <folder>]
#
# Creates an organization playbook from this playbook (templates/org/README.md): a clone whose history starts from this
# one, with this playbook's GitHub repository as its "upstream" remote, and the starter kit from templates/org/ in
# org/, filled in with the id and name. Commits on main. Pushes nothing and creates nothing on GitHub.
#   -Id    lower-case letters and digits, used in check ids (for example "acme" gives acme.roles)
#   -Name  the organization's name as people write it (for example "Acme Schools")
#   -Path  where to create it; default ~/github/ai-playbook-<id>
#   -BaseBranch  the base branch to start from; default main. Uncommitted changes in the base are not included.
# Exit code: 0 created, 1 it could not be created.
param(
    [Parameter(Mandatory = $true)][string]$Id,
    [Parameter(Mandatory = $true)][string]$Name,
    [string]$Path,
    [string]$BaseBranch = 'main'
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$Base = Split-Path -Parent $PSScriptRoot

function Stop-New([string]$Message) { Write-Output "new-org-playbook: $Message"; exit 1 }

if ($Id -cnotmatch '^[a-z][a-z0-9]{1,30}$') { Stop-New "-Id must be lower-case letters and digits, starting with a letter (got '$Id')" }
if ($Id -in @('orga', 'orgb', 'personal')) { Stop-New "-Id $Id is reserved for the example organizations" }
if (-not $Name.Trim()) { Stop-New '-Name is empty' }
if (-not $Path) { $Path = Join-Path (Join-Path $HOME 'github') "ai-playbook-$Id" }
if ($Path -match '^~([\\/]|$)') { $Path = Join-Path $HOME ($Path.Substring(1).TrimStart([char[]]'\/')) }
$Path = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Path)
if (Test-Path -LiteralPath $Path) { Stop-New "$Path already exists" }
if (Test-Path -LiteralPath (Join-Path $Base 'org/org.json')) { Stop-New "$Base is itself an organization playbook. Run this from the base playbook" }

$null = & git -C $Base rev-parse --verify --quiet "refs/heads/$BaseBranch" 2>$null
if ($LASTEXITCODE -ne 0) { Stop-New "the base playbook has no branch $BaseBranch" }
$upstreamUrl = (& git -C $Base remote get-url origin 2>$null)

& git clone -q --branch $BaseBranch $Base $Path
if ($LASTEXITCODE -ne 0) { Stop-New 'git clone failed' }
if ($BaseBranch -ne 'main') { & git -C $Path branch -q -m $BaseBranch main }
& git -C $Path remote remove origin
if ($upstreamUrl) { & git -C $Path remote add upstream $upstreamUrl } else { & git -C $Path remote add upstream $Base }

# The starter kit, with the id and name filled in.
$org = Join-Path $Path 'org'
Copy-Item -LiteralPath (Join-Path $Base 'templates/org') -Destination $org -Recurse
$match = '\b' + (($Name.Trim() -split '\s+' | ForEach-Object { [regex]::Escape($_) }) -join '\s*') + '\b'
foreach ($f in (Get-ChildItem -LiteralPath $org -Recurse -File)) {
    $t = [IO.File]::ReadAllText($f.FullName)
    if ($f.Name -eq 'org.json') {
        $j = $t | ConvertFrom-Json
        $j.id = $Id; $j.name = $Name.Trim(); $j.profileMatch = $match
        $t = ($j | ConvertTo-Json -Depth 10) + "`n"
    } else {
        $t = $t.Replace('myorg', $Id).Replace('My Org', $Name.Trim())
    }
    [IO.File]::WriteAllText($f.FullName, $t)
}
$vf = Join-Path $org 'standards/versions.json'
$v = [IO.File]::ReadAllText($vf) | ConvertFrom-Json
$os = $v.serverOs.PSObject.Properties | Select-Object -First 1
$v.serverOs = [pscustomobject]@{ $Id = $os.Value }
[IO.File]::WriteAllText($vf, ($v | ConvertTo-Json -Depth 10) + "`n")

& git -C $Path add org
& git -C $Path commit -q -m "Organization playbook for $($Name.Trim())"
if ($LASTEXITCODE -ne 0) { Stop-New "git commit failed in $Path" }

Write-Output "Created $Path"
Write-Output "  upstream: $(& git -C $Path remote get-url upstream)"
Write-Output 'Next:'
Write-Output "  1. Replace every REPLACE in $Path/org (org/README.md says what each file is for)."
Write-Output "  2. Run the tests: pwsh $Path/scripts/tests/run-tests.ps1"
Write-Output "  3. Create a private repository on GitHub, then: git -C $Path remote add origin <url>; git -C $Path push -u origin main"
exit 0
