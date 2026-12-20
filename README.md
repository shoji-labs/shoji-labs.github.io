# shoji-labs.github.io

The Shoji Labs quick-setup site: <https://shoji-labs.github.io>.

| File | What it is |
|---|---|
| `index.html` | The page: setup tabs for Windows, macOS and Linux with copy buttons, and the platform table |
| `install.ps1` | `irm https://shoji-labs.github.io/install.ps1 \| iex`: Windows PowerShell 5.1, or pwsh 7 on any OS |
| `install.sh` | `curl -fsSL https://shoji-labs.github.io/install.sh \| sh`: macOS and Linux, no sudo |

Both installers accept a dry run (`-DryRun`, `--dry-run`) and install PowerShell 7.6+ (Microsoft Store on
Windows, Homebrew on macOS, the official tarball on Linux), wmux, and the PwrVTree, PwrAgent, PwrTmux and
PwrSvg modules.
