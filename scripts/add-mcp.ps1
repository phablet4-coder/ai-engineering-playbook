# Usage: pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -Target <project folder> [-Bundle infrastructure] [-Servers a,b] [-Remove a,b]
#        pwsh ~/github/ai-playbook/scripts/add-mcp.ps1 -List
#
# Adds MCP servers to a project's .mcp.json (Claude Code project scope, committed with the project). Servers already in
# the file, including ones this script does not know, are kept. Running it again changes nothing. The servers, why
# each is set up this way, and the rules: decisions/mcp-servers.md.
# Exit code: 0 on success, 2 for a bad argument (an unknown server or bundle, or no -Target).
param(
    [string]$Target,
    [ValidateSet('infrastructure')][string]$Bundle,
    [string[]]$Servers = @(),
    [string[]]$Remove = @(),
    [switch]$List
)

$ErrorActionPreference = 'Stop'

# Bundles: infrastructure. Tested: run against the live server (decisions/mcp-servers.md says when).
# Config $null: nothing goes in .mcp.json; the server is per machine and the script only checks it.
$Catalog = [ordered]@{
    'microsoft-learn' = @{
        Bundles = @('infrastructure'); Tested = $true; Needs = 'nothing'
        About = 'Microsoft Learn docs and code samples (remote, no sign-in)'
        Config = [ordered]@{ type = 'http'; url = 'https://learn.microsoft.com/api/mcp' }
    }
    'aws-knowledge' = @{
        Bundles = @('infrastructure'); Tested = $true; Needs = 'nothing'
        About = 'AWS docs, API references, Well-Architected, regional availability (remote, no sign-in)'
        Config = [ordered]@{ type = 'http'; url = 'https://knowledge-mcp.global.api.aws' }
    }
    'azure-pricing' = @{
        Bundles = @('infrastructure'); Tested = $true; Needs = 'node (npx) and pwsh'
        About = 'Azure retail prices: official Azure MCP Server, pricing namespace, read-only'
        Config = [ordered]@{
            type = 'stdio'; command = 'pwsh'
            args = @('-NoProfile', '-Command', 'npx -y @azure/mcp@latest server start --namespace pricing --read-only')
        }
    }
    'docker' = @{
        Bundles = @('infrastructure'); Tested = $true; Needs = 'Docker Desktop with the MCP Toolkit'
        About = 'Docker MCP Toolkit gateway (per machine: checked, not written to .mcp.json)'
        Config = $null
    }
    'aws-pricing' = @{
        Bundles = @(); Tested = $false; Needs = 'Docker MCP Toolkit, and AWS credentials with pricing:* set in Docker Desktop'
        About = 'AWS Price List API through the Docker MCP gateway'
        Config = [ordered]@{ type = 'stdio'; command = 'docker'; args = @('mcp', 'gateway', 'run', '--servers', 'aws-pricing') }
    }
}

function Write-Catalog {
    Write-Output 'MCP servers (decisions/mcp-servers.md):'
    foreach ($name in $Catalog.Keys) {
        $s = $Catalog[$name]
        $tags = @()
        if ($s.Bundles.Count) { $tags += ($s.Bundles -join ', ') } else { $tags += 'pick only' }
        if (-not $s.Tested) { $tags += 'not yet tested' }
        Write-Output ("  {0,-16} {1} [{2}]. Needs: {3}" -f $name, $s.About, ($tags -join '; '), $s.Needs)
    }
}

if ($List) { Write-Catalog; exit 0 }

if (-not $Target) { Write-Output 'Give -Target <project folder>, or -List to see the servers.'; exit 2 }
if (-not (Test-Path -LiteralPath $Target -PathType Container)) { Write-Output "No such folder: $Target"; exit 2 }
$Target = (Resolve-Path -LiteralPath $Target).Path

# -Servers a,b arrives as one array element when called from another shell; split on commas either way.
$want = New-Object System.Collections.Generic.List[string]
if ($Bundle) { foreach ($name in $Catalog.Keys) { if ($Catalog[$name].Bundles -contains $Bundle) { $want.Add($name) } } }
foreach ($s in ($Servers -split ',')) { $s = $s.Trim(); if ($s -and -not $want.Contains($s)) { $want.Add($s) } }
$drop = @($Remove -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$unknown = @(@($want) + $drop | Where-Object { -not $Catalog.Contains($_) })
if ($unknown.Count) { Write-Output ("Unknown server: {0}" -f ($unknown -join ', ')); Write-Catalog; exit 2 }
if ($want.Count -eq 0 -and $drop.Count -eq 0) { Write-Output 'Nothing to do: give -Bundle, -Servers or -Remove.'; Write-Catalog; exit 2 }

$File = Join-Path $Target '.mcp.json'
$doc = [ordered]@{ mcpServers = [ordered]@{} }
if (Test-Path -LiteralPath $File) {
    $doc = Get-Content -LiteralPath $File -Raw | ConvertFrom-Json -AsHashtable
    if (-not $doc.Contains('mcpServers')) { $doc['mcpServers'] = [ordered]@{} }
}
$entries = $doc['mcpServers']
$changed = $false

foreach ($name in $want) {
    $s = $Catalog[$name]
    if ($null -eq $s.Config) {
        if ($name -eq 'docker') {
            $null = & docker mcp version 2>&1
            if ($LASTEXITCODE -eq 0) {
                Write-Output "  ok    docker: the MCP Toolkit is installed. Connect it once per machine if you have not: docker mcp client connect claude-code --global"
            } else {
                Write-Output "  warn  docker: 'docker mcp' is not available. Install Docker Desktop and turn on the MCP Toolkit (Settings, Beta features)."
            }
        }
        continue
    }
    if ($entries.Contains($name)) { Write-Output "  ok    ${name}: already in .mcp.json, left as it is"; continue }
    $entries[$name] = $s.Config
    $changed = $true
    Write-Output "  added ${name}: $($s.About)"
    if (-not $s.Tested) { Write-Output "  warn  ${name} is not yet tested. Needs: $($s.Needs). Check it with /mcp in Claude Code." }
    elseif ($s.Needs -ne 'nothing') { Write-Output "        needs: $($s.Needs)" }
}

foreach ($name in $drop) {
    if ($entries.Contains($name)) { $entries.Remove($name); $changed = $true; Write-Output "  removed $name" }
    else { Write-Output "  ok    ${name}: not in .mcp.json" }
}

if ($changed) {
    $json = $doc | ConvertTo-Json -Depth 10
    [IO.File]::WriteAllText($File, $json.Replace("`r`n", "`n") + "`n", (New-Object System.Text.UTF8Encoding($false)))
    Write-Output "Wrote $File. Commit it with the project. Claude Code asks you to approve the servers the next time it starts there."
} else {
    Write-Output "No change to $File"
}
exit 0
