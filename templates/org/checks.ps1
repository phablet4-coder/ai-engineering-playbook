# My Org's own checks, run by scripts/check-standard.ps1 after its general checks (dot-sourced, so every variable and
# helper of check-standard is here: $Org, $P, $Shape, $Protected, $Students, $HasWeb, $HasDesktop, $ProjFiles,
# $PhpFiles, $TargetFull, Add-Check, Find-InFiles, Get-Text, Format-Hits, Format-FileList and the rest).
# Name every check id "<org id>.<what>" so it can be accepted in an exception file and mapped in org/retrofit.json.
# How to write a check: scripts/README-check-standard.md, "Adding a check".

# Example: a protected app must say who its admins are in the project profile.
if ($Protected) {
    $roles = Get-Answer $P 'roles'
    if ($roles -and $roles -notmatch 'REPLACE' -and $roles -match '\badmin') { Add-Check 'myorg.roles' 'PASS' 'The profile names the admin role' '.ai/decisions/project-profile.md' }
    else { Add-Check 'myorg.roles' 'WARN' 'Protected app: name the roles, including admin, in the profile' '.ai/decisions/project-profile.md' }
}
