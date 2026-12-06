# Usage: pwsh <playbook folder>/scripts/update-from-base.ps1 [-Branch <name>]
#
# In an organization playbook (templates/org/README.md): pulls the base playbook's changes into a new branch, ready for
# a pull request. Fetches the "upstream" remote, makes the branch from main, and merges upstream/main into it. Pushes
# nothing. If the merge conflicts, it stops the merge, lists the files, and changes nothing.
# A conflict means a base file was edited here. Move that change into the base (or into org/) and run this again.
# Exit code: 0 merged (or nothing new), 1 it could not merge.
param([string]$Branch)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$Playbook = Split-Path -Parent $PSScriptRoot
function Stop-Update([string]$Message) { Write-Output "update-from-base: $Message"; exit 1 }
function Invoke-Git { $out = & git -C $Playbook @args 2>&1; return @{ Out = $out; Code = $LASTEXITCODE } }

if (-not (Test-Path -LiteralPath (Join-Path $Playbook 'org/org.json'))) { Stop-Update "$Playbook has no org/org.json: this is not an organization playbook" }
if ((Invoke-Git remote get-url upstream).Code -ne 0) { Stop-Update 'no "upstream" remote. Add the base playbook: git remote add upstream <url>' }
if ((Invoke-Git status --porcelain).Out) { Stop-Update 'there are uncommitted changes. Commit or stash them first' }

$r = Invoke-Git fetch -q upstream
if ($r.Code -ne 0) { Stop-Update "git fetch upstream failed: $($r.Out -join ' ')" }
$new = @((Invoke-Git log --oneline main..upstream/main).Out | Where-Object { $_ })
if ($new.Count -eq 0) { Write-Output 'Nothing new in the base playbook.'; exit 0 }

# Base files edited here: each one can conflict now or later.
$edited = @((Invoke-Git diff --name-only upstream/main...main).Out | Where-Object { $_ -and $_ -notmatch '^org/' -and $_ -ne '.github/README.md' })

if (-not $Branch) { $Branch = 'base-update-' + (Get-Date -Format 'yyyyMMdd') }
if ((Invoke-Git rev-parse --verify --quiet "refs/heads/$Branch").Code -eq 0) { Stop-Update "branch $Branch already exists" }
$r = Invoke-Git switch -q -c $Branch main
if ($r.Code -ne 0) { Stop-Update "could not make branch $Branch from main" }
$r = Invoke-Git merge --no-edit upstream/main
if ($r.Code -ne 0) {
    $conflicts = @((Invoke-Git diff --name-only --diff-filter=U).Out | Where-Object { $_ })
    $null = Invoke-Git merge --abort
    $null = Invoke-Git switch -q main
    $null = Invoke-Git branch -D $Branch
    Write-Output "The merge conflicts in: $($conflicts -join ', ')"
    Write-Output 'Those base files were edited in this playbook. Move each change into the base playbook (or into org/), then run this again.'
    exit 1
}

Write-Output "Merged $($new.Count) base commit(s) into branch ${Branch}:"
$new | Select-Object -First 20 | ForEach-Object { Write-Output "  $_" }
if ($edited.Count) { Write-Output "Base files edited in this playbook (move them to the base to avoid future conflicts): $($edited -join ', ')" }
Write-Output 'Next: run the tests (scripts/tests/run-tests.ps1), push the branch and open a pull request.'
exit 0
