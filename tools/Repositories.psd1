# Every public shoji-labs repository that gets a section under /docs/<repo>/.
#
#   Name       the GitHub repository (the section is /docs/<name in lower case>/)
#   Category   the group it is listed under
#   Module     the PowerShell module whose commands get pages, or $null
#   Source     where the docs build loads the module from: Gallery, or Git (a clone of the default branch)
#   Platforms  Windows, macOS, Linux, or a short note in place of one of them
#   Install    the one-line install shown at the top of the section
@{
    Categories = @('Console UI', 'Agentic', 'Providers', 'Shell', 'Home and devices', 'Build')

    Repositories = @(
        @{ Name = 'wmux';       Category = 'Console UI'; Module = $null;        Source = $null
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'irm https://shoji-labs.github.io/install.ps1 | iex' }
        @{ Name = 'VTree';      Category = 'Console UI'; Module = 'PwrVTree';   Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrVTree' }
        @{ Name = 'ShojiTty';   Category = 'Console UI'; Module = $null;        Source = $null
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'dotnet add package ShojiTty' }
        @{ Name = 'PwrTmux';    Category = 'Console UI'; Module = 'PwrTmux';    Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrTmux' }
        @{ Name = 'PwrSvg';     Category = 'Console UI'; Module = 'PwrSvg';     Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrSvg' }
        @{ Name = 'PwrAgent';   Category = 'Agentic';    Module = 'PwrAgent';   Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrAgent' }
        @{ Name = 'PwrCortex';  Category = 'Agentic';    Module = 'PwrCortex';  Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrCortex' }
        @{ Name = 'PwrGit';     Category = 'Agentic';    Module = 'PwrGit';     Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrGit' }
        @{ Name = 'PwrSqlite';  Category = 'Providers';  Module = 'PwrSqlite';  Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrSqlite' }
        @{ Name = 'PwrArchive'; Category = 'Providers';  Module = 'PwrArchive'; Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrArchive' }
        @{ Name = 'PwrSearch';  Category = 'Providers';  Module = 'PwrSearch';  Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrSearch' }
        @{ Name = 'PwrOnePass'; Category = 'Shell';      Module = 'PwrOnePass'; Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrOnePass' }
        @{ Name = 'PwrSudo';    Category = 'Shell';      Module = 'PwrSudo';    Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrSudo' }
        @{ Name = 'PwrHass';    Category = 'Home and devices'; Module = 'PwrHass';   Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrHass' }
        @{ Name = 'PwrUnifi';   Category = 'Home and devices'; Module = 'PwrUnifi';  Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrUnifi' }
        @{ Name = 'PwrPrusa';   Category = 'Home and devices'; Module = 'PwrPrusa';  Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrPrusa' }
        @{ Name = 'PwrImmich';  Category = 'Home and devices'; Module = 'PwrImmich'; Source = 'Gallery'
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = 'Install-PSResource PwrImmich' }
        @{ Name = 'PwrBuild';   Category = 'Build';      Module = 'PwrBuild';   Source = 'Git'
           Platforms = @('Windows', 'WSL')
           Install = 'git clone https://github.com/shoji-labs/PwrBuild' }
        @{ Name = 'infrastructure'; Category = 'Build';  Module = $null;        Source = $null
           Platforms = @('Windows', 'macOS', 'Linux')
           Install = $null }
    )
}
