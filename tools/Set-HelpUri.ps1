#Requires -PSEdition Core
#Requires -Version 7.0
<#
.SYNOPSIS
Points every exported command of a module at its page on shoji-labs.github.io.

.DESCRIPTION
For each exported function it sets HelpUri in [CmdletBinding()] (adding the attribute
when the function has a param block without one) and makes the page the first .LINK
of the comment-based help. For each C# [Cmdlet(...)] attribute it sets HelpUri.
Get-Help -Online then opens

  https://shoji-labs.github.io/docs/<repository>/<command>     (lower case)

Uses the PowerShell parser for .ps1/.psm1 files, so only the attribute and the help
comment change. Prints one object per command with what it did; Action 'Manual'
marks a function it could not change safely (no param block).

.PARAMETER Path
The repository clone.

.PARAMETER Repository
The GitHub repository name, which names the docs section.

.PARAMETER Command
The exported command names. Default: every Verb-Noun function and [Cmdlet] found.

.EXAMPLE
./Set-HelpUri.ps1 -Path ~/src/PwrGit -Repository PwrGit -Command (Get-Command -Module PwrGit).Name
#>
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string]$Path,
    [Parameter(Mandatory)] [string]$Repository,
    [string[]]$Command
)

$ErrorActionPreference = 'Stop'
$siteUrl = 'https://shoji-labs.github.io'

function Get-HelpUri([string]$Name) {
    "$siteUrl/docs/$($Repository.ToLowerInvariant())/$($Name.ToLowerInvariant())"
}

function Get-SourceFiles([string[]]$Extensions) {
    Get-ChildItem -Path $Path -Recurse -File -Include $Extensions | Where-Object {
        $_.FullName -notmatch '[\\/](\.git|bin|obj|lib|node_modules|[Tt]ests?)[\\/]' -and $_.Name -notmatch '\.Tests\.ps1$'
    }
}

function Get-LineIndent([string]$Text, [int]$Offset) {
    $lineStart = $Text.LastIndexOf("`n", [Math]::Max(0, $Offset - 1)) + 1
    $match = [regex]::Match($Text.Substring($lineStart), '^[ \t]*')
    $match.Value
}

function Find-HelpComment($Function, $Tokens) {
    # Comment-based help sits just inside the body, or just before the function keyword.
    $comments = $Tokens | Where-Object { $_.Kind -eq 'Comment' -and $_.Text -match '(?m)^\s*\.SYNOPSIS\b' }
    $inside = $comments | Where-Object {
        $_.Extent.StartOffset -gt $Function.Body.Extent.StartOffset -and $_.Extent.EndOffset -lt $Function.Body.Extent.EndOffset
    } | Select-Object -First 1
    if ($inside) { return $inside }
    $comments | Where-Object { $_.Extent.EndOffset -le $Function.Extent.StartOffset } |
        Where-Object { $Function.Extent.StartOffset - $_.Extent.EndOffset -lt 4 } | Select-Object -Last 1
}

function Get-ScriptEdits($File, [string]$Text, [string[]]$Names) {
    $tokens = $null; $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseInput($Text, $File.FullName, [ref]$tokens, [ref]$errors)
    $functions = $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) |
        Where-Object { ($_.Name -replace '^(global|script):', '') -in $Names }

    foreach ($function in $functions) {
        $name = $function.Name -replace '^(global|script):', ''
        $uri = Get-HelpUri $name
        $paramBlock = $function.Body.ParamBlock
        $action = @()

        # 1. HelpUri in [CmdletBinding()]
        $binding = $paramBlock.Attributes | Where-Object { $_.TypeName.Name -eq 'CmdletBinding' } | Select-Object -First 1
        if ($binding) {
            $existing = $binding.NamedArguments | Where-Object ArgumentName -eq 'HelpUri'
            if ($existing) {
                if ($existing.Argument.SafeGetValue() -ne $uri) {
                    [pscustomobject]@{ Start = $existing.Argument.Extent.StartOffset; End = $existing.Argument.Extent.EndOffset; Text = "'$uri'" }
                    $action += 'HelpUri replaced'
                }
            } else {
                $close = $binding.Extent.EndOffset - 2   # just before ')]'
                $separator = if ($binding.PositionalArguments.Count + $binding.NamedArguments.Count) { ', ' } else { '' }
                [pscustomobject]@{ Start = $close; End = $close; Text = "${separator}HelpUri = '$uri'" }
                $action += 'HelpUri added'
            }
        } elseif ($function.FindAll({ param($node) $node -is [System.Management.Automation.Language.VariableExpressionAst] -and $node.VariablePath.UserPath -eq 'args' }, $true)) {
            # [CmdletBinding()] makes unbound arguments an error, which would break a function that passes $args on.
            $action += 'Manual: uses $args (give it comment-based help with .LINK instead)'
        } elseif ($paramBlock) {
            $indent = Get-LineIndent $Text $paramBlock.Extent.StartOffset
            [pscustomobject]@{ Start = $paramBlock.Extent.StartOffset; End = $paramBlock.Extent.StartOffset; Text = "[CmdletBinding(HelpUri = '$uri')]`n$indent" }
            $action += 'CmdletBinding added'
        } else {
            $action += 'Manual: no param block'
        }

        # 2. The page as the first .LINK of the comment-based help
        $comment = Find-HelpComment $function $tokens
        if ($comment) {
            $body = $comment.Text
            $firstLink = [regex]::Match($body, '(?m)^([ \t]*)\.LINK[ \t]*\r?\n[ \t]*(\S+)')
            if ($firstLink.Success -and $firstLink.Groups[2].Value -eq $uri) {
                # already first
            } else {
                # Keywords and their content keep the help block's own indentation.
                $synopsis = [regex]::Match($body, '(?m)^([ \t]*)\.SYNOPSIS[ \t]*\r?\n([ \t]*)\S')
                $indent = $synopsis.Groups[1].Value
                $contentIndent = $synopsis.Groups[2].Value
                $anyLink = [regex]::Match($body, '(?m)^[ \t]*\.LINK\b')
                if ($anyLink.Success) {
                    # Ahead of the existing links, which then follow as related links.
                    $at = $comment.Extent.StartOffset + $anyLink.Index
                    $block = "$indent.LINK`n$contentIndent$uri`n`n"
                } else {
                    # At the end of the help, as a section of its own before '#>'.
                    $closing = $body.LastIndexOf('#>')
                    $lineStart = $body.LastIndexOf("`n", $closing) + 1
                    $closingHasOwnLine = -not $body.Substring($lineStart, $closing - $lineStart).Trim()
                    if ($closingHasOwnLine) {
                        $at = $comment.Extent.StartOffset + $lineStart
                        $endsWithBlank = $body.Substring(0, $lineStart) -match '\n[ \t]*\r?\n$'
                        $block = "$(if (-not $endsWithBlank) { "`n" })$indent.LINK`n$contentIndent$uri`n"
                    } else {
                        $at = $comment.Extent.StartOffset + $closing
                        $block = "`n`n$indent.LINK`n$contentIndent$uri`n"
                    }
                }
                [pscustomobject]@{ Start = $at; End = $at; Text = $block }
                $action += '.LINK added'
            }
        }
        [pscustomobject]@{ Kind = 'Result'; File = $File.Name; Command = $name; Action = ($action -join ', ') }
    }
}

function Get-CSharpEdits($File, [string]$Text, [string[]]$Names) {
    $pattern = '\[Cmdlet\(\s*(?<verb>Verbs\w+\.\w+|"\w+")\s*,\s*(?<noun>"[^"]+"|\w+(\.\w+)*)(?<rest>[^\]]*?)\)\]'
    foreach ($match in [regex]::Matches($Text, $pattern)) {
        $verb = $match.Groups['verb'].Value -replace '^Verbs\w+\.|"', ''
        $nounToken = $match.Groups['noun'].Value
        $noun = if ($nounToken.StartsWith('"')) { $nounToken.Trim('"') } else {
            # A constant: find its string value in the same file.
            $constant = $nounToken.Split('.')[-1]
            [regex]::Match($Text, "const\s+string\s+$constant\s*=\s*""([^""]+)""").Groups[1].Value
        }
        $name = "$verb-$noun"
        if ($Names -and $name -notin $Names) { continue }
        $uri = Get-HelpUri $name
        $rest = $match.Groups['rest']
        $existing = [regex]::Match($rest.Value, 'HelpUri\s*=\s*"([^"]*)"')
        if ($existing.Success) {
            if ($existing.Groups[1].Value -ne $uri) {
                $start = $rest.Index + $existing.Groups[1].Index
                [pscustomobject]@{ Start = $start; End = $start + $existing.Groups[1].Length; Text = $uri }
                $action = 'HelpUri replaced'
            } else { $action = '' }
        } else {
            $at = $rest.Index + $rest.Length
            [pscustomobject]@{ Start = $at; End = $at; Text = ", HelpUri = ""$uri""" }
            $action = 'HelpUri added'
        }
        [pscustomobject]@{ Kind = 'Result'; File = $File.Name; Command = $name; Action = $action }
    }
}

foreach ($file in Get-SourceFiles '*.ps1', '*.psm1', '*.cs') {
    $text = [System.IO.File]::ReadAllText($file.FullName)
    $newline = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }
    $output = if ($file.Extension -eq '.cs') { Get-CSharpEdits $file $text $Command } else { Get-ScriptEdits $file $text $Command }
    $edits = @($output | Where-Object { $_.PSObject.Properties.Name -contains 'Start' } | Sort-Object Start -Descending)
    $output | Where-Object { $_.PSObject.Properties.Name -contains 'Kind' } | Select-Object File, Command, Action

    if ($edits -and $PSCmdlet.ShouldProcess($file.FullName, "$($edits.Count) help edits")) {
        foreach ($edit in $edits) {
            $insert = if ($newline -eq "`r`n") { $edit.Text -replace "(?<!`r)`n", "`r`n" } else { $edit.Text }
            $text = $text.Substring(0, $edit.Start) + $insert + $text.Substring($edit.End)
        }
        $encoding = [System.Text.UTF8Encoding]::new($false)
        $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
        if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $encoding = [System.Text.UTF8Encoding]::new($true) }
        [System.IO.File]::WriteAllText($file.FullName, $text, $encoding)
    }
}
