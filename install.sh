#!/bin/sh
# Shoji Labs quick setup for macOS and Linux.
#
#   curl -fsSL https://shoji-labs.github.io/install.sh | sh
#   curl -fsSL https://shoji-labs.github.io/install.sh | sh -s -- --dry-run
#
# Installs, for the current user and without sudo:
#   - PowerShell 7.6+ (Homebrew on macOS, the official tarball on Linux)
#   - wmux, the session multiplexer (release tarball)
#   - the PwrVTree, PwrAgent, PwrTmux and PwrSvg modules from the PowerShell Gallery
#
# Environment overrides:
#   SHOJI_MODULES   space-separated module list (default below)
#   SHOJI_PREFIX    install root (default ~/.local)
#   SHOJI_SKIP      any of: pwsh wmux modules (space-separated)

set -eu

MIN_PWSH_MAJOR=7
MIN_PWSH_MINOR=6
MODULES="${SHOJI_MODULES:-PwrVTree PwrAgent PwrTmux PwrSvg}"
PREFIX="${SHOJI_PREFIX:-$HOME/.local}"
BIN_DIR="$PREFIX/bin"
SHARE_DIR="$PREFIX/share"
SKIP="${SHOJI_SKIP:-}"
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    -h|--help) sed -n '2,17p' "$0" 2>/dev/null || true; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

say()  { printf '\033[1;36m==>\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33mwarning:\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31merror:\033[0m %s\n' "$*" >&2; exit 1; }
run()  {
  if [ "$DRY_RUN" -eq 1 ]; then printf '   [dry-run] %s\n' "$*"; else "$@"; fi
}
skipped() { case " $SKIP " in *" $1 "*) return 0 ;; esac; return 1; }

command -v curl >/dev/null 2>&1 || die "curl is required"
command -v tar  >/dev/null 2>&1 || die "tar is required"

detect_platform() {
  case "$(uname -s)" in
    Darwin) OS=macos; PWSH_OS=osx ;;
    Linux)  OS=linux; PWSH_OS=linux ;;
    *) die "unsupported system $(uname -s); on Windows run: irm https://shoji-labs.github.io/install.ps1 | iex" ;;
  esac
  case "$(uname -m)" in
    x86_64|amd64)  ARCH=x64 ;;
    arm64|aarch64) ARCH=arm64 ;;
    *) die "unsupported architecture $(uname -m)" ;;
  esac
  LIBC=glibc
  if [ "$OS" = linux ] && ldd --version 2>&1 | grep -qi musl; then LIBC=musl; fi
}

latest_tag() {
  # $1 = owner/repo. Reads the redirect of /releases/latest: no API token, no rate limit.
  curl -fsSLI -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" \
    | sed 's|.*/tag/||'
}

link_into_bin() {
  # $1 = target, $2 = link name
  run mkdir -p "$BIN_DIR"
  run ln -sf "$1" "$BIN_DIR/$2"
}

pwsh_is_recent() {
  command -v pwsh >/dev/null 2>&1 || return 1
  ver=$(pwsh -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()' 2>/dev/null) || return 1
  major=${ver%%.*}; rest=${ver#*.}; minor=${rest%%.*}
  [ "$major" -gt "$MIN_PWSH_MAJOR" ] && return 0
  [ "$major" -eq "$MIN_PWSH_MAJOR" ] && [ "$minor" -ge "$MIN_PWSH_MINOR" ]
}

install_pwsh() {
  if pwsh_is_recent; then
    say "PowerShell $(pwsh -NoLogo -NoProfile -Command '$PSVersionTable.PSVersion.ToString()') already installed"
    return
  fi
  if [ "$OS" = macos ]; then
    # On macOS PowerShell always comes from Homebrew, so `brew upgrade` keeps it current.
    command -v brew >/dev/null 2>&1 || die 'Homebrew is required on macOS. Install it with:
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
then run this again.'
    say "Installing PowerShell with Homebrew"
    if brew list --cask powershell >/dev/null 2>&1; then
      run brew upgrade --cask powershell
    else
      run brew install --cask powershell
    fi
    return
  fi
  tag=$(latest_tag PowerShell/PowerShell); ver=${tag#v}
  [ -n "$ver" ] || die "could not find the latest PowerShell release"
  flavour="$PWSH_OS-$ARCH"
  [ "$LIBC" = musl ] && flavour="linux-musl-x64"
  url="https://github.com/PowerShell/PowerShell/releases/download/$tag/powershell-$ver-$flavour.tar.gz"
  dest="$SHARE_DIR/powershell/$ver"
  say "Installing PowerShell $ver ($flavour) into $dest"
  run mkdir -p "$dest"
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '   [dry-run] curl -fsSL %s | tar -xz -C %s\n' "$url" "$dest"
  else
    curl -fsSL "$url" | tar -xz -C "$dest"
    chmod +x "$dest/pwsh"
  fi
  link_into_bin "$dest/pwsh" pwsh
}

glibc_is_recent() {
  # The Linux wmux builds need glibc 2.39+ (Ubuntu 24.04, Debian 13, Fedora 40).
  v=$(ldd --version 2>/dev/null | head -n1 | grep -o '[0-9]\+\.[0-9]\+$' || true)
  [ -n "$v" ] || return 1
  maj=${v%%.*}; min=${v#*.}
  [ "$maj" -gt 2 ] || { [ "$maj" -eq 2 ] && [ "$min" -ge 39 ]; }
}

install_wmux() {
  if [ "$OS" = linux ]; then
    if [ "$LIBC" = musl ] || ! glibc_is_recent; then
      warn "wmux's Linux builds need glibc 2.39+; skipping it (build from source: https://github.com/shoji-labs/wmux#from-source)"
      return
    fi
  fi
  tag=$(latest_tag shoji-labs/wmux); ver=${tag#v}
  [ -n "$ver" ] || die "could not find the latest wmux release"
  name="wmux-$ver-$OS-$ARCH"
  dest="$SHARE_DIR/wmux"
  say "Installing wmux $ver ($OS-$ARCH) into $dest/$name"
  run mkdir -p "$dest"
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '   [dry-run] curl -fsSL .../%s.tar.gz | tar -xz -C %s\n' "$name" "$dest"
  else
    curl -fsSL "https://github.com/shoji-labs/wmux/releases/download/$tag/$name.tar.gz" | tar -xz -C "$dest"
    # The builds are not notarised; a browser download would be quarantined, curl's is not, but be sure.
    [ "$OS" = macos ] && xattr -dr com.apple.quarantine "$dest/$name" 2>/dev/null || true
  fi
  link_into_bin "$dest/$name/wmux" wmux
}

find_pwsh() {
  if [ -x "$BIN_DIR/pwsh" ]; then echo "$BIN_DIR/pwsh"; return; fi
  command -v pwsh 2>/dev/null || true
}

install_modules() {
  pwsh_bin=$(find_pwsh)
  if [ -z "$pwsh_bin" ] && [ "$DRY_RUN" -eq 0 ]; then
    die "pwsh not found on PATH; open a new terminal and run the script again"
  fi
  list=$(printf '%s' "$MODULES" | tr ' ' ',')
  say "Installing modules from the PowerShell Gallery: $MODULES"
  run "${pwsh_bin:-pwsh}" -NoLogo -NoProfile -Command \
    "Install-PSResource -Name $list -Scope CurrentUser -TrustRepository -ErrorAction Stop"
}

detect_platform
say "Shoji Labs setup for $OS-$ARCH$( [ "$DRY_RUN" -eq 1 ] && echo ' (dry run)')"
skipped pwsh    || install_pwsh
skipped wmux    || install_wmux
skipped modules || install_modules

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) warn "$BIN_DIR is not on your PATH. Add this line to your shell profile:
     export PATH=\"$BIN_DIR:\$PATH\"" ;;
esac

say "Done. Try it:"
cat <<'EOF'
     pwsh
     wmux new -s work      # a session that survives closing the terminal
     vtree                 # the prompt as a file manager
     claude -AttachTerminal
EOF
