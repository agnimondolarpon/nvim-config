#!/usr/bin/env bash
# ------------------------------------------------------------------
# Neovim config installer: Termux (Android) + every major Linux distro.
#
#   ./install.sh                 install everything (asks before big steps)
#   ./install.sh --yes           no questions
#   ./install.sh --dry-run       show what would happen, change nothing
#   ./install.sh --help          all options
#
# Supported package managers: pkg (Termux), apt, dnf, pacman, zypper,
# apk (Alpine), xbps (Void). Anything else still gets the user-level
# steps (Neovim, npm tools, tree-sitter, font, config link, plugins).
#
# Design rules:
#   * one failing optional step never stops the rest
#   * nothing is hardcoded to /tmp (Termux has no /tmp)
#   * re-running is safe and fast (installed packages are skipped)
#   * the old config is always backed up, never deleted
# ------------------------------------------------------------------

# Started with `sh install.sh`? Re-run under bash.
if [ -z "${BASH_VERSION:-}" ]; then
  if command -v bash >/dev/null 2>&1 && [ -f "$0" ]; then
    exec bash "$0" "$@"
  fi
  echo "error: this script needs bash. Run it with: bash install.sh" >&2
  exit 1
fi

set -Eeuo pipefail

: "${HOME:?HOME is not set}"

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CONFIG_HOME="${XDG_CONFIG_HOME:-$HOME/.config}"
NVIM_TARGET="$CONFIG_HOME/nvim"
MIN_NVIM="0.11"
MIN_TS_CLI="0.26.1"
FONT_URL="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip"
LOCAL_BIN="$HOME/.local/bin"
ORIG_PATH="$PATH"

ASSUME_YES=0
DRY_RUN=0
WITH_DEPS=1
WITH_NPM=1
WITH_FONT=1
WITH_EXTRA=0
WITH_PATH=1
COPY_MODE=0
DO_UNINSTALL=0

PLATFORM=""
PM=""
SUDO=""
TMP_ROOT=""
TMP_OWNED=0
SKIPPED=()
FAILED=()

# ---------- output helpers ----------
if [[ -t 1 ]]; then
  C_RED=$'\033[31m'; C_GREEN=$'\033[32m'; C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'; C_BOLD=$'\033[1m'; C_OFF=$'\033[0m'
else
  C_RED=""; C_GREEN=""; C_YELLOW=""; C_BLUE=""; C_BOLD=""; C_OFF=""
fi

info() { printf '%s==>%s %s\n' "$C_BLUE$C_BOLD" "$C_OFF" "$*"; }
ok()   { printf '%s ok%s  %s\n' "$C_GREEN" "$C_OFF" "$*"; }
warn() { printf '%swarn%s %s\n' "$C_YELLOW" "$C_OFF" "$*" >&2; }
die()  { printf '%serror%s %s\n' "$C_RED" "$C_OFF" "$*" >&2; exit 1; }

on_err() {
  printf '%serror%s command failed (line %s): %s\n' "$C_RED" "$C_OFF" "$1" "$2" >&2
}

cleanup() {
  if [[ "$TMP_OWNED" -eq 1 && -n "$TMP_ROOT" && -d "$TMP_ROOT" ]]; then
    rm -rf "$TMP_ROOT"
  fi
}

trap 'on_err "$LINENO" "$BASH_COMMAND"' ERR
trap cleanup EXIT

usage() {
  cat <<USAGE
Usage: ./install.sh [options]

Options:
  -y, --yes         answer "yes" to every question
  -n, --dry-run     print the commands instead of running them
      --no-deps     do not install system packages
      --no-npm      do not install language servers / formatters (npm)
      --no-font     do not install a Nerd Font
      --no-path     do not edit your shell profile (PATH)
      --extra       also install Go, Rust and Java toolchains
      --copy        copy the config to ~/.config/nvim instead of linking it
      --uninstall   remove the link and restore the newest backup
  -h, --help        show this help
USAGE
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    -y|--yes)      ASSUME_YES=1 ;;
    -n|--dry-run)  DRY_RUN=1 ;;
    --no-deps)     WITH_DEPS=0 ;;
    --no-npm)      WITH_NPM=0 ;;
    --no-font)     WITH_FONT=0 ;;
    --no-path)     WITH_PATH=0 ;;
    --extra)       WITH_EXTRA=1 ;;
    --copy)        COPY_MODE=1 ;;
    --uninstall)   DO_UNINSTALL=1 ;;
    -h|--help)     usage; exit 0 ;;
    *)             usage; die "unknown option: $1" ;;
  esac
  shift
done

# ---------- generic helpers ----------
have() { command -v "$1" >/dev/null 2>&1; }

run() {
  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  + %s\n' "$*"
    return 0
  fi
  "$@"
}

# ask "question" default(y|n)
ask() {
  local question="$1" default="${2:-y}" reply
  if [[ "$ASSUME_YES" -eq 1 ]]; then
    return 0
  fi
  if [[ ! -t 0 ]]; then
    [[ "$default" == "y" ]]
    return
  fi
  if [[ "$default" == "y" ]]; then
    read -r -p "$question [Y/n] " reply || return 1
    [[ -z "$reply" || "$reply" =~ ^[Yy] ]]
  else
    read -r -p "$question [y/N] " reply || return 1
    [[ "$reply" =~ ^[Yy] ]]
  fi
}

# version_ge A B  ->  true when A >= B
version_ge() {
  [[ "$(printf '%s\n%s\n' "$2" "$1" | sort -V | head -n1)" == "$2" ]]
}

is_wsl()  { grep -qi microsoft /proc/version 2>/dev/null; }
is_musl() { [[ -f /etc/alpine-release ]] || ldd --version 2>&1 | grep -qi musl; }

# Free space in MB for a path (empty output when unknown).
free_mb() {
  { df -Pk "$1" 2>/dev/null | awk 'NR==2 {print int($4/1024)}'; } || true
}

# Runs a command and reports whether it actually works.
works() { "$@" >/dev/null 2>&1; }

# Creates a private temp dir. Never assumes /tmp exists (Termux has none).
ensure_tmp() {
  if [[ -n "$TMP_ROOT" ]]; then
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    TMP_ROOT="${TMPDIR:-${PREFIX:-}/tmp}/nvim-config-dry-run"
    return 0
  fi

  local cand dir
  for cand in "${TMPDIR:-}" "${PREFIX:-}/tmp" /tmp /var/tmp "$HOME/.cache" "$HOME"; do
    [[ -n "$cand" ]] || continue
    mkdir -p "$cand" 2>/dev/null || continue
    [[ -d "$cand" && -w "$cand" ]] || continue
    if dir="$(mktemp -d "$cand/nvim-config.XXXXXX" 2>/dev/null)"; then
      TMP_ROOT="$dir"
      TMP_OWNED=1
      return 0
    fi
  done

  warn "could not create a temporary directory"
  return 1
}

# download URL DEST
download() {
  local url="$1" dest="$2"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  + download %s -> %s\n' "$url" "$dest"
    return 0
  fi

  if have curl; then
    curl -fL --retry 3 --retry-delay 2 --connect-timeout 20 -o "$dest" "$url"
  elif have wget; then
    wget -q --tries=3 --timeout=20 -O "$dest" "$url"
  else
    warn "need curl or wget to download $url"
    return 1
  fi
}

# extract_zip ZIP DEST [member...]   (unzip, bsdtar or python3)
extract_zip() {
  local zip="$1" dest="$2"
  shift 2
  mkdir -p "$dest"

  if have unzip; then
    unzip -oq "$zip" "$@" -d "$dest"
  elif have bsdtar; then
    bsdtar -xf "$zip" -C "$dest" "$@"
  elif have python3; then
    python3 - "$zip" "$dest" <<'PY'
import sys, zipfile
zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])
PY
  else
    warn "need unzip, bsdtar or python3 to extract archives"
    return 1
  fi
}

# ---------- platform detection ----------
detect_platform() {
  if [[ -n "${TERMUX_VERSION:-}" || "${PREFIX:-}" == *"com.termux"* \
        || -d /data/data/com.termux/files/usr ]]; then
    PLATFORM="termux"
    if have pkg; then PM="pkg"; elif have apt-get; then PM="apt"; else PM=""; fi
    return
  fi

  [[ "$(uname -s)" == "Linux" ]] \
    || die "Only Termux and Linux are supported (found: $(uname -s))."
  PLATFORM="linux"

  if   have apt-get;      then PM="apt"
  elif have dnf;          then PM="dnf"
  elif have pacman;       then PM="pacman"
  elif have zypper;       then PM="zypper"
  elif have apk;          then PM="apk"
  elif have xbps-install; then PM="xbps"
  else PM=""
  fi

  SUDO=""
  if [[ "$EUID" -ne 0 ]]; then
    if   have sudo; then SUDO="sudo"
    elif have doas; then SUDO="doas"
    fi
  fi
}

# ---------- package lists ----------
CORE=(); DEV=(); EXTRA=()

set_package_lists() {
  case "$PM" in
    pkg)
      CORE=(neovim git curl tar unzip make clang ripgrep fd)
      DEV=(nodejs python tree-sitter lua-language-server stylua shfmt termux-api)
      EXTRA=(golang rust rust-analyzer openjdk-17)
      ;;
    apt)
      CORE=(neovim git curl tar unzip make clang ripgrep fd-find ca-certificates)
      DEV=(nodejs npm python3 clangd clang-format shfmt lua-language-server)
      EXTRA=(golang-go rustc cargo rust-analyzer default-jdk-headless)
      ;;
    dnf)
      CORE=(neovim git curl tar unzip make clang clang-tools-extra ripgrep fd-find ca-certificates)
      DEV=(nodejs npm python3 shfmt lua-language-server)
      EXTRA=(golang rust cargo rust-analyzer java-latest-openjdk-devel)
      ;;
    pacman)
      CORE=(neovim git curl tar unzip make clang ripgrep fd)
      DEV=(nodejs npm python tree-sitter-cli lua-language-server stylua shfmt)
      EXTRA=(go rust rust-analyzer jdk-openjdk)
      ;;
    zypper)
      CORE=(neovim git curl tar unzip make clang clang-tools ripgrep fd)
      DEV=(nodejs npm python3 shfmt)
      EXTRA=(go rust rust-analyzer java-17-openjdk-devel)
      ;;
    apk)
      CORE=(neovim git curl tar unzip make clang build-base ripgrep fd ca-certificates)
      DEV=(nodejs npm python3 clang-extra-tools shfmt lua-language-server stylua tree-sitter-cli)
      EXTRA=(go rust cargo rust-analyzer openjdk17-jdk)
      ;;
    xbps)
      CORE=(neovim git curl tar unzip make clang clang-tools-extra ripgrep fd)
      DEV=(nodejs python3 shfmt lua-language-server stylua tree-sitter)
      EXTRA=(go rust rust-analyzer openjdk17)
      ;;
  esac
}

# shellcheck disable=SC2086  # $SUDO is intentionally unquoted (may be empty)
pm_refresh() {
  case "$PM" in
    pkg)    run env DEBIAN_FRONTEND=noninteractive pkg update -y \
              || warn "pkg update failed (continuing). If downloads fail, run: termux-change-repo" ;;
    apt)    run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get update \
              || warn "apt-get update failed (continuing)" ;;
    zypper) run $SUDO zypper --non-interactive refresh \
              || warn "zypper refresh failed (continuing)" ;;
    apk)    run $SUDO apk update || warn "apk update failed (continuing)" ;;
    xbps)   run $SUDO xbps-install -S -y || warn "xbps sync failed (continuing)" ;;
  esac
}

# True when the package is already installed (keeps re-runs fast and quiet).
pm_has() {
  case "$PM" in
    pkg|apt) dpkg-query -W -f='${Status}' "$1" 2>/dev/null | grep -q "install ok installed" ;;
    dnf|zypper) rpm -q "$1" >/dev/null 2>&1 ;;
    pacman) pacman -Qi "$1" >/dev/null 2>&1 ;;
    apk)    apk info -e "$1" >/dev/null 2>&1 ;;
    xbps)   xbps-query "$1" >/dev/null 2>&1 ;;
    *)      return 1 ;;
  esac
}

# shellcheck disable=SC2086
pm_install_one() {
  case "$PM" in
    pkg)    run env DEBIAN_FRONTEND=noninteractive pkg install -y "$1" ;;
    apt)    run $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y "$1" ;;
    dnf)    run $SUDO dnf install -y "$1" ;;
    pacman) run $SUDO pacman -S --needed --noconfirm "$1" ;;
    zypper) run $SUDO zypper --non-interactive install "$1" ;;
    apk)    run $SUDO apk add "$1" ;;
    xbps)   run $SUDO xbps-install -y "$1" ;;
  esac
}

# Installs one package at a time, so an unknown package only skips itself.
install_packages() {
  local pkg
  for pkg in "$@"; do
    if pm_has "$pkg"; then
      ok "$pkg (already installed)"
    elif pm_install_one "$pkg"; then
      ok "$pkg"
    else
      warn "could not install: $pkg (skipped)"
      SKIPPED+=("$pkg")
    fi
  done
}

# Debian/Ubuntu name the binary `fdfind`; the config expects `fd`.
link_fd() {
  if ! have fd && have fdfind; then
    run mkdir -p "$LOCAL_BIN"
    run ln -sf "$(command -v fdfind)" "$LOCAL_BIN/fd"
    ok "linked fdfind -> fd"
  fi
}

# ---------- preflight ----------
preflight() {
  local mb
  mb="$(free_mb "$HOME")"
  if [[ -n "$mb" && "$mb" -lt 500 ]]; then
    warn "only ${mb} MB free in $HOME; plugins, parsers and the font need about 500 MB"
  fi

  if have curl; then
    if ! curl -fsI --max-time 10 https://github.com >/dev/null 2>&1; then
      warn "cannot reach github.com. Downloads (plugins, Neovim, font) will fail until you are online."
    fi
  fi
}

# ---------- Neovim ----------
nvim_version() {
  have nvim || { echo "0"; return; }
  nvim --version 2>/dev/null | head -n1 \
    | sed -nE 's/^NVIM v?([0-9]+\.[0-9]+(\.[0-9]+)?).*/\1/p' | head -n1
}

ensure_nvim() {
  local current
  current="$(nvim_version)"
  current="${current:-0}"

  if version_ge "$current" "$MIN_NVIM"; then
    ok "Neovim $current"
    return 0
  fi

  warn "Neovim $MIN_NVIM or newer is required (found: $current)"

  if [[ "$PLATFORM" == "termux" ]]; then
    if [[ "$PM" == "pkg" ]] && ask "Upgrade Termux packages to get a newer Neovim?" y; then
      run env DEBIAN_FRONTEND=noninteractive pkg upgrade -y \
        || warn "pkg upgrade failed"
      run env DEBIAN_FRONTEND=noninteractive pkg install -y neovim \
        || warn "could not install neovim"
      hash -r
    else
      warn "Run: pkg update && pkg upgrade -y && pkg install neovim"
    fi
    return 0
  fi

  if is_musl; then
    warn "Official Neovim binaries do not run on musl (Alpine). Use your package manager (edge/community) or build from source."
    return 0
  fi

  local arch
  case "$(uname -m)" in
    x86_64|amd64)    arch="x86_64" ;;
    aarch64|arm64)   arch="arm64" ;;
    *)
      warn "No prebuilt Neovim for $(uname -m). Install a newer Neovim yourself."
      return 0
      ;;
  esac

  if ! ask "Download the latest official Neovim into ~/.local/opt?" y; then
    warn "Skipped. Install Neovim >= $MIN_NVIM yourself."
    return 0
  fi

  ensure_tmp || return 0
  local url="https://github.com/neovim/neovim/releases/latest/download/nvim-linux-$arch.tar.gz"
  local tarball="$TMP_ROOT/nvim-linux-$arch.tar.gz"

  run mkdir -p "$HOME/.local/opt" "$LOCAL_BIN"

  if ! download "$url" "$tarball"; then
    warn "Neovim download failed"
    FAILED+=("neovim download")
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  + extract %s into ~/.local/opt and link ~/.local/bin/nvim\n' "$tarball"
    return 0
  fi

  local top
  top="$(tar -tzf "$tarball" 2>/dev/null | head -n1 | cut -d/ -f1 || true)"
  if [[ -z "$top" ]]; then
    warn "downloaded Neovim archive is not valid"
    FAILED+=("neovim archive")
    return 0
  fi

  rm -rf "${HOME:?}/.local/opt/$top"
  if ! tar -xzf "$tarball" -C "$HOME/.local/opt"; then
    warn "could not extract Neovim"
    FAILED+=("neovim extract")
    return 0
  fi

  ln -sfn "$HOME/.local/opt/$top/bin/nvim" "$LOCAL_BIN/nvim"
  hash -r

  if works "$LOCAL_BIN/nvim" --version; then
    ok "Neovim $(nvim_version) installed to ~/.local/opt/$top"
  else
    rm -f "$LOCAL_BIN/nvim"
    hash -r
    warn "the downloaded Neovim does not run on this system (glibc too old?). Install Neovim >= $MIN_NVIM another way."
    FAILED+=("neovim runtime")
  fi
}

# ---------- language servers / formatters (npm) ----------
NPM_PACKAGES=(
  typescript
  typescript-language-server
  vscode-langservers-extracted
  bash-language-server
  yaml-language-server
  pyright
  prettier
)

npm_global() {
  if [[ "$PLATFORM" == "termux" ]]; then
    run npm install -g "$@"
  else
    run npm install -g --prefix "$HOME/.local" "$@"
  fi
}

install_npm_tools() {
  if ! have npm; then
    warn "npm not found, skipping language servers (install nodejs and npm first)"
    return 0
  fi

  if have node; then
    local major
    major="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
    if [[ "$major" -lt 18 ]]; then
      warn "Node.js $major is too old for most language servers (need 18+). Some npm tools may fail."
    fi
  fi

  info "Installing language servers and prettier via npm"

  if npm_global "${NPM_PACKAGES[@]}"; then
    ok "npm tools installed"
    return 0
  fi

  warn "batch install failed, trying one by one"
  local pkg
  for pkg in "${NPM_PACKAGES[@]}"; do
    if npm_global "$pkg"; then
      ok "$pkg"
    else
      warn "could not install: $pkg (skipped)"
      SKIPPED+=("npm:$pkg")
    fi
  done
}

# ---------- tree-sitter CLI ----------
ts_version() {
  tree-sitter --version 2>/dev/null | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+' | head -n1 || true
}

ts_ok() {
  local ver
  have tree-sitter || return 1
  ver="$(ts_version)"
  [[ -n "$ver" ]] && version_ge "$ver" "$MIN_TS_CLI"
}

linux_arch() {
  case "$(uname -m)" in
    x86_64|amd64)  echo "x86_64" ;;
    aarch64|arm64) echo "arm64" ;;
    *)             echo "" ;;
  esac
}

ensure_tree_sitter() {
  if [[ "$DRY_RUN" -eq 0 ]] && ts_ok; then
    ok "tree-sitter CLI $(ts_version)"
    return 0
  fi

  if [[ "$PLATFORM" == "linux" && "$WITH_NPM" -eq 1 ]]; then
    local arch ts_arch=""
    arch="$(linux_arch)"
    case "$arch" in
      x86_64) ts_arch="x64" ;;
      arm64)  ts_arch="arm64" ;;
    esac

    # 1) official release binary (no Node needed, not blocked by npm script rules)
    if [[ -n "$ts_arch" ]] && ! is_musl && ensure_tmp; then
      info "Installing tree-sitter CLI from the official release"
      local gz="$TMP_ROOT/tree-sitter.gz"
      local url="https://github.com/tree-sitter/tree-sitter/releases/latest/download/tree-sitter-linux-$ts_arch.gz"
      if download "$url" "$gz"; then
        if [[ "$DRY_RUN" -eq 1 ]]; then
          printf '  + gunzip into %s/tree-sitter\n' "$LOCAL_BIN"
        else
          mkdir -p "$LOCAL_BIN"
          if gunzip -c "$gz" > "$LOCAL_BIN/tree-sitter" 2>/dev/null; then
            chmod +x "$LOCAL_BIN/tree-sitter"
            hash -r
          else
            rm -f "$LOCAL_BIN/tree-sitter"
          fi
        fi
      fi
    fi

    # 2) npm, 3) cargo
    if [[ "$DRY_RUN" -eq 0 ]] && ! ts_ok && have npm; then
      info "Trying tree-sitter CLI via npm"
      npm install -g --prefix "$HOME/.local" --allow-scripts=tree-sitter-cli tree-sitter-cli \
        || warn "npm install of tree-sitter-cli failed"
      hash -r
    fi
    if [[ "$DRY_RUN" -eq 0 ]] && ! ts_ok && have cargo; then
      info "Trying tree-sitter CLI via cargo (slow)"
      cargo install --locked tree-sitter-cli || warn "cargo install of tree-sitter-cli failed"
      hash -r
    fi
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    return 0
  fi

  if ! have tree-sitter; then
    warn "tree-sitter CLI not found. Syntax highlighting parsers (:TSInstallMine) will not install."
    FAILED+=("tree-sitter CLI")
    return 0
  fi

  local ver
  ver="$(ts_version)"
  if ts_ok; then
    ok "tree-sitter CLI $ver"
  else
    warn "tree-sitter CLI ${ver:-unknown} is missing or older than $MIN_TS_CLI. :TSInstallMine will refuse to run."
    FAILED+=("tree-sitter CLI >= $MIN_TS_CLI")
  fi
}

# stylua is not in every distro repo; fetch the official binary instead.
ensure_stylua() {
  if have stylua || [[ "$PLATFORM" != "linux" ]]; then
    return 0
  fi

  local arch sty_arch=""
  arch="$(linux_arch)"
  case "$arch" in
    x86_64) sty_arch="x86_64" ;;
    arm64)  sty_arch="aarch64" ;;
  esac
  if [[ -z "$sty_arch" ]] || is_musl; then
    return 0
  fi

  ensure_tmp || return 0
  info "Installing stylua (Lua formatter)"
  local zip="$TMP_ROOT/stylua.zip"
  local url="https://github.com/JohnnyMorganz/StyLua/releases/latest/download/stylua-linux-$sty_arch.zip"

  if ! download "$url" "$zip"; then
    warn "could not download stylua (optional)"
    SKIPPED+=("stylua")
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  + extract stylua into %s\n' "$LOCAL_BIN"
    return 0
  fi

  if extract_zip "$zip" "$TMP_ROOT/stylua" && [[ -f "$TMP_ROOT/stylua/stylua" ]]; then
    mkdir -p "$LOCAL_BIN"
    cp "$TMP_ROOT/stylua/stylua" "$LOCAL_BIN/stylua"
    chmod +x "$LOCAL_BIN/stylua"
    hash -r
    if works stylua --version; then
      ok "stylua"
    else
      rm -f "$LOCAL_BIN/stylua"
      warn "stylua binary does not run here (optional)"
      SKIPPED+=("stylua")
    fi
  else
    warn "could not unpack stylua (optional)"
    SKIPPED+=("stylua")
  fi
}

# ---------- Nerd Font ----------
install_font() {
  info "Nerd Font (needed for file icons)"

  local default="y" skip_reason=""

  if [[ "$PLATFORM" == "termux" ]]; then
    if [[ -f "$HOME/.termux/font.ttf" ]]; then
      skip_reason="a custom Termux font is already installed (~/.termux/font.ttf)"
      default="n"
    fi
  else
    if is_wsl; then
      skip_reason="WSL: the font must be installed on Windows, not here"
      default="n"
    elif [[ -z "${DISPLAY:-}${WAYLAND_DISPLAY:-}" && -n "${SSH_CONNECTION:-}${SSH_TTY:-}" ]]; then
      skip_reason="remote session: the font belongs on the machine you connect from"
      default="n"
    elif have fc-list && fc-list 2>/dev/null | grep -qi "JetBrainsMono Nerd"; then
      ok "JetBrainsMono Nerd Font is already installed"
      return 0
    fi
  fi

  if [[ -n "$skip_reason" ]]; then
    if [[ "$ASSUME_YES" -eq 1 ]]; then
      warn "font skipped: $skip_reason"
      return 0
    fi
    warn "$skip_reason"
  fi

  if ! have curl && ! have wget; then
    warn "curl or wget is required for the font download, skipping"
    return 0
  fi

  if ! ask "Install JetBrainsMono Nerd Font? (large download)" "$default"; then
    return 0
  fi

  ensure_tmp || return 0
  local dir="$TMP_ROOT/font"
  local mb
  mb="$(free_mb "$TMP_ROOT")"
  if [[ -n "$mb" && "$mb" -lt 400 ]]; then
    warn "only ${mb} MB free for temporary files; the font download may fail"
  fi

  run rm -rf "$dir"
  run mkdir -p "$dir"

  if ! download "$FONT_URL" "$dir/font.zip"; then
    warn "font download failed (skipped)"
    FAILED+=("font download")
    return 0
  fi

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  + unpack and install the font\n'
    return 0
  fi

  if [[ "$PLATFORM" == "termux" ]]; then
    # extract just the one file we need, fall back to the full archive
    extract_zip "$dir/font.zip" "$dir/files" 'JetBrainsMonoNerdFontMono-Regular.ttf' 2>/dev/null \
      || extract_zip "$dir/font.zip" "$dir/files" \
      || { warn "could not unpack the font archive"; FAILED+=("font unpack"); return 0; }

    local font
    font="$(find "$dir/files" -name 'JetBrainsMonoNerdFontMono-Regular.ttf' | head -n1 || true)"
    [[ -n "$font" ]] || font="$(find "$dir/files" -name '*NerdFont-Regular.ttf' | head -n1 || true)"
    if [[ -z "$font" ]]; then
      warn "font file not found in the archive"
      FAILED+=("font file")
      return 0
    fi

    mkdir -p "$HOME/.termux"
    cp "$font" "$HOME/.termux/font.ttf"
    if have termux-reload-settings; then
      termux-reload-settings || true
    fi
    ok "font installed (~/.termux/font.ttf). Restart Termux if icons look wrong."
  else
    extract_zip "$dir/font.zip" "$dir/files" \
      || { warn "could not unpack the font archive"; FAILED+=("font unpack"); return 0; }

    mkdir -p "$HOME/.local/share/fonts/JetBrainsMonoNerdFont"
    find "$dir/files" -name '*.ttf' -exec cp {} "$HOME/.local/share/fonts/JetBrainsMonoNerdFont/" \;
    if have fc-cache; then
      fc-cache -f >/dev/null 2>&1 || true
    fi
    ok "font installed. Select 'JetBrainsMono Nerd Font' in your terminal settings."
  fi
}

# ---------- link config ----------
link_config() {
  local resolved=""
  if [[ -e "$NVIM_TARGET" ]]; then
    resolved="$(readlink -f "$NVIM_TARGET" 2>/dev/null || true)"
  fi

  # The repo already lives at ~/.config/nvim (or is linked there).
  if [[ -n "$resolved" && "$resolved" == "$REPO_DIR" ]]; then
    ok "config is already in place at $NVIM_TARGET"
    return 0
  fi

  if [[ "$COPY_MODE" -eq 1 ]]; then
    info "Copying $REPO_DIR -> $NVIM_TARGET"
  else
    info "Linking $REPO_DIR -> $NVIM_TARGET"
  fi

  run mkdir -p "$CONFIG_HOME"

  if [[ -e "$NVIM_TARGET" || -L "$NVIM_TARGET" ]]; then
    local backup="$NVIM_TARGET.bak.$(date +%Y%m%d%H%M%S)"
    warn "existing config found, moving it to $backup"
    run mv "$NVIM_TARGET" "$backup"
  fi

  if [[ "$COPY_MODE" -eq 1 ]]; then
    run cp -a "$REPO_DIR" "$NVIM_TARGET"
    ok "copied"
  else
    run ln -s "$REPO_DIR" "$NVIM_TARGET"
    ok "linked (keep this folder; deleting it breaks the link, or re-run with --copy)"
  fi
}

# ---------- plugins ----------
sync_plugins() {
  info "Downloading plugins (first run, this can take a few minutes)"

  if [[ "$DRY_RUN" -eq 1 ]]; then
    printf '  + nvim --headless "+Lazy! install" +qa\n'
    return 0
  fi

  if ! have nvim; then
    warn "nvim not found, skipping plugin download"
    FAILED+=("plugins")
    return 0
  fi
  if ! have git; then
    warn "git not found, plugins cannot be downloaded. Install git, then open nvim and run :Lazy"
    FAILED+=("plugins")
    return 0
  fi

  local -a tcmd=()
  if have timeout; then
    tcmd=(timeout 900)
  fi

  export GIT_TERMINAL_PROMPT=0
  local attempt
  for attempt in 1 2; do
    if "${tcmd[@]+"${tcmd[@]}"}" nvim --headless "+Lazy! install" +qa; then
      ok "plugins installed"
      return 0
    fi
    warn "plugin download attempt $attempt did not finish"
  done

  warn "Open nvim and run :Lazy to retry."
  FAILED+=("plugins")
}

# ---------- PATH ----------
persist_path() {
  if [[ "$PLATFORM" != "linux" || "$WITH_PATH" -ne 1 ]]; then
    return 0
  fi
  if [[ ":$ORIG_PATH:" == *":$LOCAL_BIN:"* || ! -d "$LOCAL_BIN" ]]; then
    return 0
  fi

  local rc line
  case "$(basename "${SHELL:-bash}")" in
    zsh)  rc="$HOME/.zshrc";                   line='export PATH="$HOME/.local/bin:$PATH"' ;;
    fish) rc="$HOME/.config/fish/config.fish"; line='fish_add_path -g "$HOME/.local/bin"' ;;
    *)    rc="$HOME/.bashrc";                  line='export PATH="$HOME/.local/bin:$PATH"' ;;
  esac

  if grep -qsF '# added by nvim-config' "$rc"; then
    return 0
  fi

  if ask "Add ~/.local/bin to your PATH in $rc?" y; then
    if [[ "$DRY_RUN" -eq 1 ]]; then
      printf '  + append PATH line to %s\n' "$rc"
    else
      mkdir -p "$(dirname "$rc")"
      printf '\n# added by nvim-config\n%s\n' "$line" >> "$rc"
      ok "PATH updated in $rc (open a new terminal to apply it)"
    fi
  else
    warn "add this to your shell profile:  export PATH=\"\$HOME/.local/bin:\$PATH\""
  fi
}

# ---------- uninstall ----------
do_uninstall() {
  info "Uninstalling"

  if [[ -L "$NVIM_TARGET" && "$(readlink -f "$NVIM_TARGET")" == "$REPO_DIR" ]]; then
    run rm "$NVIM_TARGET"
    ok "link removed"
  else
    warn "$NVIM_TARGET is not a link to this repository, leaving it alone"
  fi

  local latest
  latest="$(ls -d "$NVIM_TARGET".bak.* 2>/dev/null | sort | tail -n1 || true)"

  if [[ -n "$latest" && ! -e "$NVIM_TARGET" ]]; then
    run mv "$latest" "$NVIM_TARGET"
    ok "restored $latest"
  fi

  info "Plugins and caches were kept. Remove them with:"
  printf '  rm -rf ~/.local/share/nvim ~/.local/state/nvim ~/.cache/nvim\n'
}

# ---------- main ----------
main() {
  detect_platform

  if [[ "$DO_UNINSTALL" -eq 1 ]]; then
    do_uninstall
    exit 0
  fi

  # user-level tools (nvim, tree-sitter, npm bins) go to ~/.local/bin
  export PATH="$LOCAL_BIN:$PATH"
  export npm_config_fund=false npm_config_audit=false npm_config_update_notifier=false

  info "Platform: $PLATFORM${PM:+ (package manager: $PM)}"
  if [[ "$DRY_RUN" -eq 1 ]]; then
    warn "dry run: nothing will be changed"
  else
    preflight
  fi

  if [[ "$WITH_DEPS" -eq 1 ]]; then
    if [[ -z "$PM" ]]; then
      warn "no supported package manager found, skipping system packages"
    elif [[ "$PLATFORM" == "linux" && "$EUID" -ne 0 && -z "$SUDO" ]]; then
      warn "need root, sudo or doas to install packages, skipping system packages"
    else
      set_package_lists
      info "Refreshing package index"
      pm_refresh
      info "Installing core packages"
      install_packages "${CORE[@]}"
      info "Installing development tools"
      install_packages "${DEV[@]}"

      if [[ "$WITH_EXTRA" -eq 1 ]]; then
        info "Installing Go / Rust / Java toolchains"
        install_packages "${EXTRA[@]}"
      fi
    fi
  fi

  if [[ "$PLATFORM" == "linux" ]]; then
    link_fd
  fi

  ensure_nvim

  if [[ "$WITH_NPM" -eq 1 ]]; then
    install_npm_tools
  fi

  ensure_tree_sitter
  ensure_stylua

  if [[ "$WITH_FONT" -eq 1 ]]; then
    install_font
  fi

  link_config
  sync_plugins
  persist_path

  echo
  info "Done."

  if [[ "${#SKIPPED[@]}" -gt 0 ]]; then
    warn "skipped (optional): ${SKIPPED[*]}"
    warn "install them by hand later if you need them"
  fi

  if [[ "${#FAILED[@]}" -gt 0 ]]; then
    warn "needs attention: ${FAILED[*]}"
    warn "fix the cause (usually network or disk space) and run ./install.sh again; it is safe to repeat"
  fi

  cat <<NEXT

Next steps:
  1. open nvim
  2. :checkhealth      (check for problems)
  3. :LspServers       (see which language servers are active)
  4. :TSInstallMine    (install syntax parsers, needs tree-sitter CLI >= $MIN_TS_CLI)
NEXT

  if [[ "$PLATFORM" == "termux" ]]; then
    echo "  5. clipboard: install the Termux:API app too (the termux-api package is already installed)"
  fi
}

main "$@"

