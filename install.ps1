# Shoji Labs quick setup for Windows, macOS and Linux.
#
#   irm https://shoji-labs.github.io/install.ps1 | iex
#
# Runs in Windows PowerShell 5.1 and in PowerShell 7 on any OS, and installs for the current user:
#   - PowerShell 7.6+    Windows: Microsoft Store (via winget)   macOS: Homebrew   Linux: the official tarball
#   - wmux               Windows: winget   macOS and Linux: the release tarball, linked into ~/.local/bin
#   - the PwrVTree, PwrAgent, PwrTmux and PwrSvg modules from the PowerShell Gallery
# On macOS and Linux nothing needs sudo.
#
# Dry run:  & ([scriptblock]::Create((irm https://shoji-labs.github.io/install.ps1))) -DryRun
#
# Windows PowerShell 5.1 parses this file, so: no ternaries, no ?? operators, no $IsWindows
# without the version check, and nothing outside the Unix functions that needs .NET Core.

param(
    [switch]$DryRun,
    [string[]]$Modules = @('PwrVTree', 'PwrAgent', 'PwrTmux', 'PwrSvg'),
    [string]$Prefix
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest's progress bar slows downloads tenfold in 5.1
$minimumPwsh = [version]'7.6'

$runningOnWindows = $PSVersionTable.PSVersion.Major -lt 6 -or $IsWindows
if (-not $runningOnWindows -and -not $Prefix) { $Prefix = Join-Path $HOME '.local' }

function Write-Step([string]$Text) { Write-Information "==> $Text" -InformationAction Continue }

function Invoke-Step([string]$Description, [scriptblock]$Action) {
    if ($DryRun) { Write-Information "   [dry-run] $Description" -InformationAction Continue; return }
    & $Action
}

function Get-PwshVersion([string]$Path) {
    if (-not $Path) { return $null }
    $text = & $Path -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()'
    return [version](($text -split '-')[0])
}

function Install-GalleryModules([string]$PwshPath) {
    if (-not $Modules) { return }
    $moduleList = $Modules -join ','
    Write-Step "Installing modules from the PowerShell Gallery: $($Modules -join ', ')"
    Invoke-Step "pwsh -Command Install-PSResource -Name $moduleList -Scope CurrentUser -TrustRepository" {
        & $PwshPath -NoLogo -NoProfile -Command "Install-PSResource -Name $moduleList -Scope CurrentUser -TrustRepository -ErrorAction Stop"
        if ($LASTEXITCODE -ne 0) { throw "Install-PSResource failed with exit code $LASTEXITCODE" }
    }
}

# ---------------------------------------------------------------- Windows

function Get-WindowsPwshPath {
    $command = Get-Command pwsh -ErrorAction SilentlyContinue
    if ($command) { return $command.Source }
    # The Store package's app execution alias, before this session's PATH knows about it.
    $storeAlias = Join-Path $env:LOCALAPPDATA (Join-Path 'Microsoft' (Join-Path 'WindowsApps' 'pwsh.exe'))
    if (Test-Path $storeAlias) { return $storeAlias }
    return $null
}

function Install-WingetPackage([string]$Id, [string]$Source = 'winget') {
    Invoke-Step "winget install --id $Id --source $Source" {
        winget install --id $Id --exact --source $Source --silent `
            --accept-package-agreements --accept-source-agreements
        # "Already installed" and "no newer version" come back as non-zero codes; only real errors fail.
        $alreadyInstalled = -1978335189, -1978335135
        if ($LASTEXITCODE -ne 0 -and $alreadyInstalled -notcontains $LASTEXITCODE) {
            throw "winget install $Id failed with exit code $LASTEXITCODE"
        }
    }
}

function Update-SessionPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $user = [Environment]::GetEnvironmentVariable('Path', 'User')
    $env:Path = "$machine;$user"
}

function Install-OnWindows {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw 'winget was not found. Install "App Installer" from the Microsoft Store, then run this again.'
    }
    Write-Step "Shoji Labs setup for Windows ($env:PROCESSOR_ARCHITECTURE)"

    $pwshVersion = Get-PwshVersion (Get-WindowsPwshPath)
    if ($pwshVersion -and $pwshVersion -ge $minimumPwsh) {
        Write-Step "PowerShell $pwshVersion already installed"
    } else {
        # The Microsoft Store package: updates itself, needs no admin rights, and
        # is the one PowerShell's own docs recommend for Windows.
        Write-Step 'Installing PowerShell 7 from the Microsoft Store'
        Install-WingetPackage '9MZ1SNWT0N5D' 'msstore'
    }

    Write-Step 'Installing wmux'
    Install-WingetPackage 'HomeOps.wmux'

    Update-SessionPath
    $pwshPath = Get-WindowsPwshPath
    if (-not $pwshPath) {
        if (-not $DryRun) { throw 'pwsh was not found after installing it; open a new terminal and run this again.' }
        $pwshPath = 'pwsh'
    }
    Install-GalleryModules $pwshPath
}

# ---------------------------------------------------------------- macOS and Linux

function Get-UnixPlatform {
    $arch = switch ([System.Runtime.InteropServices.RuntimeInformation]::OSArchitecture.ToString()) {
        'X64'   { 'x64' }
        'Arm64' { 'arm64' }
        default { throw "unsupported architecture $_" }
    }
    $libc = 'glibc'
    $glibc = $null
    if ($IsLinux) {
        $lddText = (& ldd --version 2>&1 | Out-String)
        if ($lddText -match 'musl') { $libc = 'musl' }
        elseif ($lddText -match '(\d+\.\d+)\s*\r?\n') { $glibc = [version]$Matches[1] }
    }
    $os = 'linux'
    if ($IsMacOS) { $os = 'macos' }
    [pscustomobject]@{ Os = $os; Arch = $arch; Libc = $libc; Glibc = $glibc }
}

function Get-LatestReleaseTag([string]$Repository) {
    # The /releases/latest redirect needs no API token and has no rate limit.
    $response = Invoke-WebRequest -Method Head -Uri "https://github.com/$Repository/releases/latest"
    return ($response.BaseResponse.RequestMessage.RequestUri.AbsoluteUri -split '/tag/')[-1]
}

function Expand-ReleaseTarball([string]$Uri, [string]$Destination) {
    Invoke-Step "download $Uri and extract into $Destination" {
        New-Item -ItemType Directory -Force -Path $Destination | Out-Null
        $tarball = Join-Path ([System.IO.Path]::GetTempPath()) ([System.IO.Path]::GetRandomFileName() + '.tar.gz')
        try {
            Invoke-WebRequest -Uri $Uri -OutFile $tarball
            & tar -xzf $tarball -C $Destination
            if ($LASTEXITCODE -ne 0) { throw "tar failed with exit code $LASTEXITCODE" }
        } finally {
            Remove-Item -LiteralPath $tarball -Force -ErrorAction SilentlyContinue
        }
    }
}

function Set-BinLink([string]$Target, [string]$Name) {
    $binDirectory = Join-Path $Prefix 'bin'
    $link = Join-Path $binDirectory $Name
    Invoke-Step "link $link -> $Target" {
        New-Item -ItemType Directory -Force -Path $binDirectory | Out-Null
        New-Item -ItemType SymbolicLink -Force -Path $link -Target $Target | Out-Null
    }
    return $link
}

function Install-UnixPwsh($Platform) {
    $current = Get-PwshVersion (Join-Path $PSHOME 'pwsh')
    if ($current -ge $minimumPwsh) {
        Write-Step "PowerShell $current already installed"
        return (Join-Path $PSHOME 'pwsh')
    }
    if ($Platform.Os -eq 'macos') {
        # On macOS PowerShell always comes from Homebrew, so `brew upgrade` keeps it current.
        if (-not (Get-Command brew -ErrorAction SilentlyContinue)) {
            throw 'Homebrew is required on macOS. Install it from https://brew.sh, then run this again.'
        }
        Write-Step "PowerShell $current is older than $minimumPwsh; upgrading with Homebrew"
        Invoke-Step 'brew upgrade --cask powershell' {
            & brew upgrade --cask powershell
            if ($LASTEXITCODE -ne 0) { & brew install --cask powershell }
        }
        return (Join-Path (Join-Path (& brew --prefix) 'bin') 'pwsh')
    }
    $tag = Get-LatestReleaseTag 'PowerShell/PowerShell'
    $version = $tag.TrimStart('v')
    $flavour = if ($Platform.Os -eq 'macos') { "osx-$($Platform.Arch)" } else { "linux-$($Platform.Arch)" }
    if ($Platform.Libc -eq 'musl') { $flavour = 'linux-musl-x64' }
    $destination = Join-Path (Join-Path (Join-Path $Prefix 'share') 'powershell') $version
    Write-Step "Installing PowerShell $version ($flavour) into $destination"
    Expand-ReleaseTarball "https://github.com/PowerShell/PowerShell/releases/download/$tag/powershell-$version-$flavour.tar.gz" $destination
    $pwshPath = Join-Path $destination 'pwsh'
    Invoke-Step "chmod +x $pwshPath" { & chmod +x $pwshPath }
    return (Set-BinLink $pwshPath 'pwsh')
}

function Install-UnixWmux($Platform) {
    if ($Platform.Os -eq 'linux' -and ($Platform.Libc -eq 'musl' -or $Platform.Glibc -lt [version]'2.39')) {
        Write-Warning "wmux's Linux builds need glibc 2.39+; skipping it. Build from source: https://github.com/shoji-labs/wmux#from-source"
        return
    }
    $tag = Get-LatestReleaseTag 'shoji-labs/wmux'
    $name = "wmux-$($tag.TrimStart('v'))-$($Platform.Os)-$($Platform.Arch)"
    $destination = Join-Path (Join-Path $Prefix 'share') 'wmux'
    Write-Step "Installing $name into $destination"
    Expand-ReleaseTarball "https://github.com/shoji-labs/wmux/releases/download/$tag/$name.tar.gz" $destination
    $folder = Join-Path $destination $name
    if ($Platform.Os -eq 'macos') {
        # The builds are not notarised. A browser download would be quarantined; this one is not, but be sure.
        Invoke-Step "xattr -dr com.apple.quarantine $folder" { & xattr -dr com.apple.quarantine $folder 2>$null }
    }
    Set-BinLink (Join-Path $folder 'wmux') 'wmux' | Out-Null
}

function Install-OnUnix {
    $platform = Get-UnixPlatform
    Write-Step "Shoji Labs setup for $($platform.Os)-$($platform.Arch)"
    $pwshPath = Install-UnixPwsh $platform
    Install-UnixWmux $platform
    Install-GalleryModules $pwshPath

    $binDirectory = Join-Path $Prefix 'bin'
    if (($env:PATH -split [System.IO.Path]::PathSeparator) -notcontains $binDirectory) {
        Write-Warning "$binDirectory is not on your PATH. Add it in your shell profile: export PATH=`"$binDirectory`:`$PATH`""
    }
}

# ---------------------------------------------------------------- main

if ($DryRun) { Write-Step 'Dry run: nothing will be installed' }
if ($runningOnWindows) { Install-OnWindows } else { Install-OnUnix }

Write-Step 'Done. Open a new terminal and try:'
Write-Information @'
     pwsh
     wmux new -s work      # a session that survives closing the window and dropped SSH
     vtree                 # the prompt as a file manager
     claude -AttachTerminal
'@ -InformationAction Continue
