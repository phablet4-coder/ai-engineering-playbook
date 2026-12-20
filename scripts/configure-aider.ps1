#requires -Version 7.2
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$Model,
    [string]$Path = '.aider.conf.yml'
)
$ErrorActionPreference = 'Stop'
if ($Model -cnotmatch '\A[a-zA-Z0-9][a-zA-Z0-9._/-]*\z') { throw 'Use the LM Studio model key.' }
$file = Get-Item -LiteralPath $Path
if ($file.LinkType -or $file.PSIsContainer) { throw 'Use a regular configuration file.' }
$text = [IO.File]::ReadAllText($file.FullName)
$pattern = [regex]'(?m)^model:[ \t]+lm_studio/[a-zA-Z0-9._/-]+[ \t]*(?=\r?$)'
if ($pattern.Matches($text).Count -ne 1 -or [regex]::Matches($text,'(?m)^model:').Count -ne 1) {
    throw 'Expected one plain LM Studio model line. Edit custom YAML manually.'
}
$output = $pattern.Replace($text,"model: lm_studio/$Model")
if ($output -cne $text -and $PSCmdlet.ShouldProcess($file.FullName,"Set LM Studio model to $Model")) {
    [IO.File]::WriteAllText($file.FullName,$output)
}
