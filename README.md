# shoji-labs.github.io

The Shoji Labs site: <https://shoji-labs.github.io>. Quick setup for every platform, and a
documentation section for every repository.

| Path | What it is |
|---|---|
| `index.html` | The home page: setup tabs for Windows, macOS and Linux, and the platform table |
| `install.ps1` | `irm https://shoji-labs.github.io/install.ps1 \| iex`: Windows PowerShell 5.1, or pwsh 7 on any OS |
| `install.sh` | `curl -fsSL https://shoji-labs.github.io/install.sh \| sh`: macOS and Linux, no sudo |
| `assets/` | The docs pages' stylesheet and copy buttons |
| `tools/Repositories.psd1` | The repositories that get a docs section, their module, category and platforms |
| `tools/Build-Docs.ps1` | Builds the site into `_site/`, with the docs |
| `tools/Export-CommandHelp.ps1` | Reads a module's help as JSON, in its own pwsh process |
| `tools/Set-HelpUri.ps1` | Points a repository's commands at their docs pages |
| `tools/Test-HelpUri.ps1` | Checks that every command of a module does |

Both installers accept a dry run (`-DryRun`, `--dry-run`). They install PowerShell 7.6+ (from the
Microsoft Store on Windows, Homebrew on macOS and the official tarball on Linux), then wmux, then the
PwrVTree, PwrAgent, PwrTmux and PwrSvg modules.

## Documentation

Each repository has a section at `/docs/<repository>/`, made from its README. A repository
that ships a PowerShell module also gets a page per exported command, built from `Get-Help`. Names in
URLs are lower case:

```
https://shoji-labs.github.io/docs/<repository>/                the section
https://shoji-labs.github.io/docs/<repository>/<command>       a command
```

`Get-Help <command> -Online` opens the command's page, because every command declares that URL:

- **Functions:** `[CmdletBinding(HelpUri = '<url>')]`, and the same URL as the first `.LINK` of the
  comment-based help. A function that passes `$args` on cannot take `[CmdletBinding()]`, so it uses
  `.LINK` alone.
- **C# cmdlets:** `[Cmdlet(Verbs..., "Noun", HelpUri = "<url>")]`.

A manifest has no `HelpInfoURI`. That key is only for `Update-Help`, which needs a HelpInfo.xml
and help cabinets at the URL, and none are published.

### Adding a command or a repository

```powershell
# A new command: give it its URL, then check the module
./tools/Set-HelpUri.ps1 -Path ~/src/PwrGit -Repository PwrGit -Command New-GitThing
./tools/Test-HelpUri.ps1 -Path ~/src/PwrGit/PwrGit.psd1 -Repository PwrGit | Where-Object { -not $_.Ok }

# A new repository: add it to tools/Repositories.psd1, then preview
./tools/Build-Docs.ps1 -Repository PwrNew -ModuleSource Installed
```

### Publishing

The Pages workflow builds and deploys on every push to main, once a day, and on a
`repository_dispatch` of type `docs`. It loads Gallery modules at their released version and clones
the ones in `Source = 'Git'`. Its job summary lists every command whose online-help URL is wrong, and
`/docs/help-uri-report.json` has the same list.
