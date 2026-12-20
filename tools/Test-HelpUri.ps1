#Requires -PSEdition Core
#Requires -Version 7.0
<#
.SYNOPSIS
Checks that every exported command of a module opens its shoji-labs.github.io page from Get-Help -Online.

.DESCRIPTION
Loads the module in a fresh pwsh, through the same Export-CommandHelp.ps1 the docs build uses, and
returns one object per command. Ok is true when the HelpUri attribute, or the first .LINK of the
comment-based help, is the command's docs URL and neither points anywhere else.

.PARAMETER Path
The module's .psd1 (a clone, or an installed copy).

.PARAMETER Repository
The GitHub repository name, which names the docs section.

.EXAMPLE
./Test-HelpUri.ps1 -Path ~/src/PwrGit/PwrGit.psd1 -Repository PwrGit | Where-Object { -not $_.Ok }
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)] [string]$Path,
    [Parameter(Mandatory)] [string]$Repository
)

$ErrorActionPreference = 'Stop'
$pwsh = Join-Path $PSHOME ($IsWindows ? 'pwsh.exe' : 'pwsh')
$json = & $pwsh -NoLogo -NoProfile -NonInteractive -File (Join-Path $PSScriptRoot 'Export-CommandHelp.ps1') -Module $Path 2>&1
if ($LASTEXITCODE -ne 0) { throw "could not load $Path`: $(($json | Select-Object -Last 5) -join ' ')" }
$help = ($json -join "`n") | ConvertFrom-Json -Depth 8

foreach ($command in $help.Commands) {
    $expected = "https://shoji-labs.github.io/docs/$($Repository.ToLowerInvariant())/$($command.Name.ToLowerInvariant())"
    $firstLink = ($command.Links | Where-Object Uri | Select-Object -First 1).Uri
    $problems = @()
    if ($command.HelpUri -and $command.HelpUri -ne $expected) { $problems += "HelpUri is $($command.HelpUri)" }
    if ($firstLink -and $firstLink -ne $expected) { $problems += "first .LINK is $firstLink" }
    if (-not $command.HelpUri -and -not $firstLink) { $problems += 'no HelpUri and no .LINK' }
    [pscustomobject]@{
        Module  = $help.Module
        Version = $help.Version
        Command = $command.Name
        Ok      = -not $problems
        Problem = $problems -join '; '
    }
}
