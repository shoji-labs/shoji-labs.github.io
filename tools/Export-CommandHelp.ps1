#Requires -PSEdition Core
#Requires -Version 7.0
<#
.SYNOPSIS
Writes the help of every command a module exports, as JSON, for Build-Docs.ps1.

.DESCRIPTION
Runs in its own pwsh process, one per module, so modules that load assemblies
or change the session cannot affect one another or the build.

.PARAMETER Module
A module name on PSModulePath, or the path to its .psd1.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [string]$Module
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function ConvertTo-PlainText($Paragraphs) {
    # Help text arrives as an array of objects with a Text property, or as strings.
    $lines = foreach ($paragraph in @($Paragraphs)) {
        if ($null -eq $paragraph) { continue }
        if ($paragraph -is [string]) { $paragraph } else { $paragraph.Text }
    }
    (($lines | Where-Object { $_ }) -join "`n`n").Trim()
}

function Test-GeneratedSynopsis([string]$Synopsis, [string]$Name) {
    # Without written help, PowerShell's synopsis is just the syntax line or the name.
    $trimmed = $Synopsis.Trim()
    return (-not $trimmed) -or $trimmed -eq $Name -or $trimmed.StartsWith("$Name ") -or $trimmed.StartsWith("`n$Name")
}

# -PassThru also returns any ScriptsToProcess script as a module of its own; keep the one named for the module.
$moduleName = [System.IO.Path]::GetFileNameWithoutExtension($Module)
$imported = Import-Module $Module -PassThru -Force -WarningAction SilentlyContinue 3>$null 6>$null |
    Where-Object Name -eq $moduleName | Select-Object -First 1

$commands = @($imported.ExportedCommands.Values | Where-Object CommandType -in 'Function', 'Cmdlet', 'Filter')
if (-not $commands) {
    # A module that defines its functions as global: exports nothing; find them by the file they came from.
    $commands = @(Get-Command -CommandType Function | Where-Object {
        $_.ScriptBlock.File -and $_.ScriptBlock.File.StartsWith($imported.ModuleBase) -and $_.Name -match '^\w+(-\w+)+$'
    })
}
$commands = $commands | Sort-Object Name

$result = foreach ($command in $commands) {
    $help = Get-Help $command.Name -Full -ErrorAction SilentlyContinue
    $synopsis = ''
    if ($help -and $help.Synopsis -and -not (Test-GeneratedSynopsis $help.Synopsis $command.Name)) {
        $synopsis = $help.Synopsis.Trim()
    }

    $parameters = foreach ($parameter in @($help.parameters.parameter)) {
        if (-not $parameter) { continue }
        $metadata = $command.Parameters[$parameter.name]
        [ordered]@{
            Name          = $parameter.name
            Type          = if ($metadata) { $metadata.ParameterType.Name } else { "$($parameter.type.name)" }
            Required      = "$($parameter.required)" -eq 'true'
            Position      = "$($parameter.position)"
            PipelineInput = "$($parameter.pipelineInput)"
            Default       = "$($parameter.defaultValue)"
            Aliases       = if ($metadata) { @($metadata.Aliases) } else { @() }
            Description   = ConvertTo-PlainText $parameter.description
        }
    }

    $examples = foreach ($example in @($help.examples.example)) {
        if (-not $example) { continue }
        [ordered]@{
            Title   = ("$($example.title)" -replace '^-+\s*|\s*-+$', '').Trim()
            Code    = "$($example.code)".Trim()
            Remarks = ConvertTo-PlainText $example.remarks
        }
    }

    $links = foreach ($link in @($help.relatedLinks.navigationLink)) {
        if (-not $link) { continue }
        [ordered]@{ Text = "$($link.linkText)".Trim(); Uri = "$($link.uri)".Trim() }
    }

    $syntax = (Get-Command $command.Name -Syntax) -split "`r?`n" |
        Where-Object { $_.Trim() } | ForEach-Object { $_.Trim() }

    [ordered]@{
        Name        = $command.Name
        CommandType = "$($command.CommandType)"
        Synopsis    = $synopsis
        Description = ConvertTo-PlainText $help.description
        Syntax      = @($syntax)
        Parameters  = @($parameters)
        Examples    = @($examples)
        Inputs      = ConvertTo-PlainText (@($help.inputTypes.inputType) | ForEach-Object { $_.type.name })
        Outputs     = ConvertTo-PlainText (@($help.returnValues.returnValue) | ForEach-Object { $_.type.name })
        Notes       = ConvertTo-PlainText $help.alertSet.alert
        Links       = @($links)
        HelpUri     = "$($command.HelpUri)"
        Aliases     = @(Get-Alias -Definition $command.Name -ErrorAction SilentlyContinue |
                        Where-Object { $_.Source -eq $imported.Name } | ForEach-Object Name)
    }
}

[ordered]@{
    Module      = $imported.Name
    Version     = "$($imported.Version)"
    Description = "$($imported.Description)"
    HelpInfoUri = "$($imported.HelpInfoUri)"
    Commands    = @($result)
} | ConvertTo-Json -Depth 6
