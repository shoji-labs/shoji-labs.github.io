#Requires -PSEdition Core
#Requires -Version 7.0
<#
.SYNOPSIS
Builds the site into a folder: the static pages plus a /docs/ section for every repository.

.DESCRIPTION
For each repository in Repositories.psd1 it writes:

  docs/<repo>/index.html          the README, rendered by GitHub, with the command list
  docs/<repo>/<command>.html      one page per exported command, from Get-Help

All names in URLs are lower case, so a command's online help is

  https://shoji-labs.github.io/docs/<repo>/<command>

which is what the command's HelpUri and first .LINK must be. The build reports
every command whose HelpUri or .LINK differs, in help-uri-report.json and the
GitHub Actions job summary.

Needs gh (authenticated, for READMEs and Markdown rendering) and git.

.PARAMETER OutputPath
The folder to write the site into. It is emptied first.

.PARAMETER Repository
Build only these repositories (by name). The docs index still lists them all.

.PARAMETER ModuleSource
Installed: use the modules already on PSModulePath (local preview).
Fetch: install Gallery modules into a private folder and clone Git ones (CI).
#>
[CmdletBinding()]
param(
    [string]$OutputPath = (Join-Path $PSScriptRoot '..' '_site'),
    [string[]]$Repository,
    [ValidateSet('Installed', 'Fetch')]
    [string]$ModuleSource = 'Fetch'
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

$siteRoot = Resolve-Path (Join-Path $PSScriptRoot '..')
$siteUrl = 'https://shoji-labs.github.io'
$organisation = 'shoji-labs'
$catalog = Import-PowerShellDataFile (Join-Path $PSScriptRoot 'Repositories.psd1')
$exportScript = Join-Path $PSScriptRoot 'Export-CommandHelp.ps1'
$workPath = Join-Path ([System.IO.Path]::GetTempPath()) "shoji-docs-$PID"

function ConvertTo-Html([string]$Text) { [System.Net.WebUtility]::HtmlEncode($Text) }

function Get-Slug([string]$Name) { $Name.ToLowerInvariant() }

function Get-CommandUri([string]$RepositoryName, [string]$CommandName) {
    "$siteUrl/docs/$(Get-Slug $RepositoryName)/$(Get-Slug $CommandName)"
}

function ConvertTo-Paragraphs([string]$Text) {
    if (-not $Text) { return '' }
    ($Text -split "(`r?`n){2,}" | Where-Object { $_.Trim() } | ForEach-Object {
        $block = $_.TrimEnd()
        if ($block -match '^( {4}|\t)') { "<pre><code>$(ConvertTo-Html $block)</code></pre>" }
        else { "<p>$((ConvertTo-Html $block.Trim()) -replace "`r?`n", '<br>')</p>" }
    }) -join "`n"
}

# ------------------------------------------------------------------ README

function Get-ReadmeMarkdown([string]$Name) {
    $markdown = gh api "repos/$organisation/$Name/readme" -H 'Accept: application/vnd.github.raw' 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    ($markdown -join "`n")
}

function Resolve-RelativeLinks([string]$Markdown, [string]$Name) {
    # Relative links work on github.com but not here: images go to raw content, the rest to the blob view.
    $isRelative = '(?!https?:|mailto:|#|/|data:)'
    $raw = "https://raw.githubusercontent.com/$organisation/$Name/HEAD/"
    $blob = "https://github.com/$organisation/$Name/blob/HEAD/"
    $toAbsolute = {
        param($path)
        if ($path -match '\.(png|gif|jpe?g|svg|webp)(\?|#|$)') { $raw + $path } else { $blob + $path }
    }
    $Markdown = [regex]::Replace($Markdown, "\]\($isRelative([^)\s]+)", { param($m) '](' + (& $toAbsolute $m.Groups[1].Value) })
    [regex]::Replace($Markdown, "(src|href)=""$isRelative([^""]+)""", { param($m) $m.Groups[1].Value + '="' + (& $toAbsolute $m.Groups[2].Value) + '"' })
}

function ConvertFrom-Markdown([string]$Markdown, [string]$Name) {
    $request = Join-Path $workPath "$Name-readme.json"
    @{ text = $Markdown; mode = 'gfm'; context = "$organisation/$Name" } | ConvertTo-Json | Set-Content $request
    $html = (gh api markdown --input $request) -join "`n"
    if ($LASTEXITCODE -ne 0) { throw "GitHub could not render the README of $Name" }
    # The page header already names the repository, so drop the README's own first heading.
    $html = [regex]::Replace($html, '(?s)^\s*<div class="markdown-heading"[^>]*><h1.*?</div>', '')
    # GitHub prefixes heading ids with user-content- and fixes the anchors with script; do it here instead.
    $html -replace 'id="user-content-', 'id="'
}

# ------------------------------------------------------------------ modules

function Get-ModuleSourcePath($Entry) {
    if ($ModuleSource -eq 'Installed') { return $Entry.Module }
    if ($Entry.Source -eq 'Git') {
        $clone = Join-Path $workPath 'clones' $Entry.Name
        git clone --quiet --depth 1 "https://github.com/$organisation/$($Entry.Name).git" $clone 2>&1 | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "git clone of $($Entry.Name) failed" }
        return (Join-Path $clone "$($Entry.Module).psd1")
    }
    $modules = Join-Path $workPath 'modules'
    New-Item -ItemType Directory -Force -Path $modules | Out-Null
    # Save-PSResource also saves the RequiredModules, side by side in the same folder.
    Save-PSResource -Name $Entry.Module -Repository PSGallery -Path $modules -TrustRepository -Quiet
    $manifest = Get-ChildItem (Join-Path $modules $Entry.Module) -Recurse -Filter "$($Entry.Module).psd1" |
        Sort-Object { $_.FullName.Length } | Select-Object -First 1
    return $manifest.FullName
}

function Get-ModuleHelp($Entry) {
    $source = Get-ModuleSourcePath $Entry
    $pwsh = Join-Path $PSHOME 'pwsh'
    if ($IsWindows) { $pwsh += '.exe' }
    # Saved modules sit in a private folder; put it on PSModulePath so RequiredModules resolve.
    $savedModules = Join-Path $workPath 'modules'
    $previousPath = $env:PSModulePath
    $env:PSModulePath = $savedModules + [System.IO.Path]::PathSeparator + $env:PSModulePath
    $errorFile = Join-Path $workPath "$($Entry.Module)-errors.txt"
    try {
        $json = & $pwsh -NoLogo -NoProfile -NonInteractive -File $exportScript -Module $source 2>$errorFile
    } finally {
        $env:PSModulePath = $previousPath
    }
    if ($LASTEXITCODE -ne 0 -or -not $json) {
        $reason = (Get-Content $errorFile -ErrorAction SilentlyContinue | Where-Object { $_.Trim() } |
            ForEach-Object { $_ -replace '\x1b\[[0-9;]*m', '' } | Select-Object -Last 6) -join ' '
        throw "could not read the help of $($Entry.Module): $reason"
    }
    ($json -join "`n") | ConvertFrom-Json -Depth 8
}

# ------------------------------------------------------------------ pages

function Get-Navigation([string]$Current) {
    $groups = foreach ($category in $catalog.Categories) {
        $items = foreach ($entry in $catalog.Repositories | Where-Object Category -eq $category) {
            $class = if ($entry.Name -eq $Current) { ' class="current"' } else { '' }
            "<li><a$class href=""/docs/$(Get-Slug $entry.Name)/"">$($entry.Name)</a></li>"
        }
        "<h4>$category</h4><ul>$($items -join '')</ul>"
    }
    "<nav class=""side""><a class=""brand"" href=""/"">Shoji Labs</a><a class=""all"" href=""/docs/"">All docs</a>$($groups -join '')</nav>"
}

function Write-Page([string]$Path, [string]$Title, [string]$Current, [string]$Body, [switch]$Mermaid) {
    $script = ''
    if ($Mermaid) {
        $script = @'
<script type="module">
  import mermaid from 'https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs';
  const blocks = document.querySelectorAll('pre[lang="mermaid"], .highlight-source-mermaid pre');
  blocks.forEach(pre => { const div = document.createElement('div'); div.className = 'mermaid';
    div.textContent = pre.textContent; (pre.closest('.highlight') || pre).replaceWith(div); });
  mermaid.initialize({ startOnLoad: false, theme: 'dark' });
  mermaid.run();
</script>
'@
    }
    $html = @"
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>$(ConvertTo-Html $Title) · Shoji Labs</title>
<link rel="stylesheet" href="/assets/docs.css">
</head>
<body>
<div class="layout">
$(Get-Navigation $Current)
<main class="doc">
$Body
</main>
</div>
<script src="/assets/copy.js"></script>
$script
</body>
</html>
"@
    New-Item -ItemType Directory -Force -Path (Split-Path $Path) | Out-Null
    Set-Content -Path $Path -Value $html -NoNewline
}

function Get-PlatformBadges($Entry) {
    ($Entry.Platforms | ForEach-Object { "<span class=""badge"">$_</span>" }) -join ' '
}

function Write-RepositoryPage($Entry, $Help, [string]$ReadmeHtml) {
    $slug = Get-Slug $Entry.Name
    $install = ''
    if ($Entry.Install) {
        $install = "<div class=""code""><pre>$(ConvertTo-Html $Entry.Install)</pre></div>"
    }
    $commands = ''
    if ($Help) {
        $rows = foreach ($command in $Help.Commands) {
            $synopsis = if ($command.Synopsis) { ConvertTo-Html $command.Synopsis } else { '<span class="dim">No synopsis yet.</span>' }
            "<tr><td><a href=""/docs/$slug/$(Get-Slug $command.Name)""><code>$($command.Name)</code></a></td><td>$synopsis</td></tr>"
        }
        $commands = @"
<section id="commands">
<h2>Commands</h2>
<p class="dim">$($Help.Module) $($Help.Version). <code>Get-Help &lt;command&gt; -Online</code> opens these pages.</p>
<table class="commands"><tbody>
$($rows -join "`n")
</tbody></table>
</section>
"@
    }
    $body = @"
<header class="doc-head">
<h1>$($Entry.Name)</h1>
<p class="meta">$(Get-PlatformBadges $Entry) · <a href="https://github.com/$organisation/$($Entry.Name)">GitHub</a></p>
$install
</header>
$commands
<section class="readme markdown-body">
$ReadmeHtml
</section>
"@
    Write-Page (Join-Path $OutputPath 'docs' $slug 'index.html') $Entry.Name $Entry.Name $body -Mermaid
}

function Write-CommandPage($Entry, $Help, $Command) {
    $slug = Get-Slug $Entry.Name
    $parts = [System.Collections.Generic.List[string]]::new()
    $parts.Add("<p class=""crumbs""><a href=""/docs/$slug/"">$($Entry.Name)</a> · $($Help.Module) $($Help.Version)</p>")
    $parts.Add("<h1>$($Command.Name)</h1>")
    if ($Command.Synopsis) { $parts.Add("<p class=""lede"">$(ConvertTo-Html $Command.Synopsis)</p>") }

    $parts.Add('<h2>Syntax</h2>')
    $parts.Add("<div class=""code""><pre>$(ConvertTo-Html ($Command.Syntax -join "`n`n"))</pre></div>")
    if ($Command.Aliases) { $parts.Add("<p class=""dim"">Aliases: $(($Command.Aliases | ForEach-Object { "<code>$_</code>" }) -join ', ')</p>") }

    if ($Command.Description) {
        $parts.Add('<h2>Description</h2>')
        $parts.Add((ConvertTo-Paragraphs $Command.Description))
    }

    if ($Command.Examples) {
        $parts.Add('<h2>Examples</h2>')
        $number = 0
        foreach ($example in $Command.Examples) {
            $number++
            $title = $example.Title -replace '^(EXAMPLE|Example)\s*\d+\s*[:.-]?\s*', ''
            $parts.Add("<h3>Example $number$(if ($title) { ': ' + (ConvertTo-Html $title) })</h3>")
            if ($example.Code) { $parts.Add("<div class=""code""><pre>$(ConvertTo-Html $example.Code)</pre></div>") }
            $parts.Add((ConvertTo-Paragraphs $example.Remarks))
        }
    }

    if ($Command.Parameters) {
        $parts.Add('<h2>Parameters</h2>')
        foreach ($parameter in $Command.Parameters) {
            $facts = @("Type <code>$(ConvertTo-Html $parameter.Type)</code>")
            if ($parameter.Required) { $facts += 'Required' }
            if ($parameter.Position -and $parameter.Position -ne 'named') { $facts += "Position $($parameter.Position)" }
            if ($parameter.PipelineInput -and $parameter.PipelineInput -notmatch '^false') { $facts += "Pipeline input: $(ConvertTo-Html $parameter.PipelineInput)" }
            if ($parameter.Default -and $parameter.Default -notmatch '^(None|False)$') { $facts += "Default <code>$(ConvertTo-Html $parameter.Default)</code>" }
            if ($parameter.Aliases) { $facts += "Aliases $(($parameter.Aliases | ForEach-Object { "<code>$_</code>" }) -join ', ')" }
            $parts.Add("<h3 id=""$(Get-Slug $parameter.Name)"">-$($parameter.Name)</h3>")
            $parts.Add("<p class=""facts"">$($facts -join ' · ')</p>")
            $parts.Add((ConvertTo-Paragraphs $parameter.Description))
        }
    }

    foreach ($section in @(@('Inputs', $Command.Inputs), @('Outputs', $Command.Outputs), @('Notes', $Command.Notes))) {
        if ($section[1]) { $parts.Add("<h2>$($section[0])</h2>"); $parts.Add((ConvertTo-Paragraphs $section[1])) }
    }

    $expected = Get-CommandUri $Entry.Name $Command.Name
    $related = @($Command.Links | Where-Object { $_.Uri -and $_.Uri -ne $expected } | ForEach-Object {
        "<li><a href=""$(ConvertTo-Html $_.Uri)"">$(ConvertTo-Html ($_.Text ? $_.Text : $_.Uri))</a></li>"
    })
    $related += @($Command.Links | Where-Object { -not $_.Uri -and $_.Text } | ForEach-Object {
        $target = $Help.Commands | Where-Object Name -eq $_.Text | Select-Object -First 1
        if ($target) { "<li><a href=""/docs/$slug/$(Get-Slug $target.Name)""><code>$($target.Name)</code></a></li>" }
        else { "<li>$(ConvertTo-Html $_.Text)</li>" }
    })
    $related += "<li><a href=""https://github.com/$organisation/$($Entry.Name)"">$($Entry.Name) on GitHub</a></li>"
    $parts.Add('<h2>Related links</h2>')
    $parts.Add("<ul>$($related -join '')</ul>")

    $path = Join-Path $OutputPath 'docs' $slug "$(Get-Slug $Command.Name).html"
    Write-Page $path "$($Command.Name) ($($Entry.Name))" $Entry.Name ($parts -join "`n")
}

function Write-DocsIndex {
    $groups = foreach ($category in $catalog.Categories) {
        $cards = foreach ($entry in $catalog.Repositories | Where-Object Category -eq $category) {
            "<a class=""card"" href=""/docs/$(Get-Slug $entry.Name)/""><b>$($entry.Name)</b><span>$(Get-PlatformBadges $entry)</span></a>"
        }
        "<h2>$category</h2><div class=""cards"">$($cards -join '')</div>"
    }
    $body = @"
<h1>Documentation</h1>
<p class="lede">Every Shoji Labs repository, with a page for each PowerShell command.
<code>Get-Help &lt;command&gt; -Online</code> opens that command's page.</p>
$($groups -join "`n")
"@
    Write-Page (Join-Path $OutputPath 'docs' 'index.html') 'Documentation' '' $body
}

# ------------------------------------------------------------------ HelpUri check

function Get-HelpUriFindings($Entry, $Help) {
    foreach ($command in $Help.Commands) {
        $expected = Get-CommandUri $Entry.Name $command.Name
        $firstLink = ($command.Links | Where-Object Uri | Select-Object -First 1).Uri
        $problems = @()
        if ($command.HelpUri -ne $expected) { $problems += if ($command.HelpUri) { "HelpUri is $($command.HelpUri)" } else { 'no HelpUri' } }
        if ($firstLink -and $firstLink -ne $expected) { $problems += "first .LINK is $firstLink" }
        [pscustomobject]@{
            Repository = $Entry.Name; Module = $Help.Module; Command = $command.Name
            Expected = $expected; Ok = -not $problems; Problem = $problems -join '; '
        }
    }
}

# ------------------------------------------------------------------ main

if (Test-Path $OutputPath) { Remove-Item $OutputPath -Recurse -Force }
New-Item -ItemType Directory -Force -Path $OutputPath, $workPath | Out-Null
$OutputPath = (Resolve-Path $OutputPath).Path

foreach ($static in 'index.html', 'install.sh', 'install.ps1', '.nojekyll', 'assets') {
    $from = Join-Path $siteRoot $static
    if (Test-Path $from) { Copy-Item $from -Destination $OutputPath -Recurse -Force }
}

$selected = $catalog.Repositories | Where-Object { -not $Repository -or $_.Name -in $Repository }
$findings = [System.Collections.Generic.List[object]]::new()
$failures = [System.Collections.Generic.List[string]]::new()

foreach ($entry in $selected) {
    Write-Verbose "Building $($entry.Name)"
    $help = $null
    if ($entry.Module) {
        try {
            $help = Get-ModuleHelp $entry
            foreach ($command in $help.Commands) { Write-CommandPage $entry $help $command }
            Get-HelpUriFindings $entry $help | ForEach-Object { $findings.Add($_) }
        } catch {
            $failures.Add("$($entry.Name): $_")
            Write-Warning "$($entry.Name): $_"
        }
    }
    $markdown = Get-ReadmeMarkdown $entry.Name
    $readme = if ($markdown) { ConvertFrom-Markdown (Resolve-RelativeLinks $markdown $entry.Name) $entry.Name }
              elseif ($help -and $help.Description) { "<p>$(ConvertTo-Html $help.Description)</p>" }
              else { '' }
    Write-RepositoryPage $entry $help $readme
}
Write-DocsIndex

$report = [ordered]@{
    Built    = (Get-Date).ToUniversalTime().ToString('o')
    Failures = @($failures)
    Commands = @($findings)
}
$report | ConvertTo-Json -Depth 4 | Set-Content (Join-Path $OutputPath 'docs' 'help-uri-report.json')

$wrong = @($findings | Where-Object { -not $_.Ok })
$summary = @("## Docs build", '', "$($findings.Count) commands, $($wrong.Count) without the right online-help URL, $($failures.Count) modules that failed.", '')
if ($wrong) {
    $summary += '| Module | Command | Problem |', '|---|---|---|'
    $summary += $wrong | ForEach-Object { "| $($_.Module) | $($_.Command) | $($_.Problem) |" }
}
if ($failures) { $summary += '', '### Failed', ''; $summary += $failures | ForEach-Object { "- $_" } }
if ($env:GITHUB_STEP_SUMMARY) { $summary -join "`n" | Add-Content $env:GITHUB_STEP_SUMMARY }

Remove-Item $workPath -Recurse -Force -ErrorAction SilentlyContinue
[pscustomobject]@{
    OutputPath     = $OutputPath
    Repositories   = @($selected).Count
    Commands       = $findings.Count
    WrongHelpUri   = $wrong.Count
    FailedModules  = $failures.Count
}
