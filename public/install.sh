#!/bin/sh
# Stynx installer for macOS and Linux.
#
#   curl -fsSL https://stynx.app/install.sh | sh
#
# Installs the Stynx desktop app from the latest GitHub release, and the
# `stynx` CLI with cargo when cargo is available. Run it again to update.
#
# Environment:
#   STYNX_SKIP_CLI=1   do not install the CLI
#   STYNX_SKIP_APP=1   do not install the desktop app

set -eu

REPO="maulanasdqn/stynx-code"
API="https://api.github.com/repos/$REPO/releases?per_page=30"
ICON_URL="https://stynx.app/icon-512.png"

if [ -t 1 ]; then
  BOLD=$(printf '\033[1m'); DIM=$(printf '\033[2m'); RED=$(printf '\033[31m'); GREEN=$(printf '\033[32m'); RESET=$(printf '\033[0m')
else
  BOLD=""; DIM=""; RED=""; GREEN=""; RESET=""
fi

say() { printf '%s\n' "$*"; }
step() { printf '%s==>%s %s\n' "$BOLD" "$RESET" "$*"; }
done_() { printf '%s✓%s %s\n' "$GREEN" "$RESET" "$*"; }
fail() { printf '%serror:%s %s\n' "$RED" "$RESET" "$*" >&2; exit 1; }

need() { command -v "$1" >/dev/null 2>&1 || fail "'$1' is required but was not found"; }

need curl
need uname

TMP=$(mktemp -d 2>/dev/null || mktemp -d -t stynx)
MOUNT=""
cleanup() {
  [ -n "$MOUNT" ] && hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true
  rm -rf "$TMP"
}
trap cleanup EXIT INT TERM

# Print "<version> <url>" for the newest desktop release that has an asset
# matching the given regex. Release builds can fail on one platform, so older
# releases are checked too.
find_asset() {
  pattern=$1
  curl -fsSL -H "Accept: application/vnd.github+json" "$API" -o "$TMP/releases.json" \
    || fail "could not reach GitHub Releases"
  tr ',' '\n' < "$TMP/releases.json" \
    | sed -n -e 's/^[[:space:]]*"tag_name":[[:space:]]*"\([^"]*\)".*/tag \1/p' \
             -e 's/^[[:space:]]*"browser_download_url":[[:space:]]*"\([^"]*\)".*/url \1/p' \
    | awk -v pat="$pattern" '
        $1 == "tag" { tag = ($2 ~ /^desktop-v/) ? substr($2, 10) : "" }
        $1 == "url" && tag != "" && $2 ~ pat { print tag, $2; exit }
      '
}

download() {
  step "Downloading ${DIM}$(basename "$1")${RESET}"
  curl -fL --progress-bar "$1" -o "$2" || fail "download failed: $1"
}

install_mac() {
  case "$(uname -m)" in
    arm64 | aarch64) pattern='_aarch64\.dmg$' ;;
    x86_64) pattern='_x64\.dmg$' ;;
    *) fail "unsupported Mac architecture: $(uname -m)" ;;
  esac
  found=$(find_asset "$pattern")
  [ -n "$found" ] || fail "no macOS build found on GitHub Releases"
  version=${found%% *}; url=${found#* }

  download "$url" "$TMP/Stynx.dmg"
  step "Installing Stynx $version"
  MOUNT=$(hdiutil attach "$TMP/Stynx.dmg" -nobrowse -readonly -noautoopen 2>/dev/null | awk -F '\t' '/\/Volumes\// { print $NF; exit }')
  [ -d "$MOUNT/Stynx.app" ] || fail "Stynx.app was not found in the disk image"

  dest=/Applications
  [ -w "$dest" ] || dest="$HOME/Applications"
  mkdir -p "$dest"
  rm -rf "$dest/Stynx.app"
  cp -R "$MOUNT/Stynx.app" "$dest/"
  hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true
  MOUNT=""
  # The app is not notarized yet, so remove the download quarantine flag.
  xattr -dr com.apple.quarantine "$dest/Stynx.app" 2>/dev/null || true
  done_ "Stynx $version installed to $dest/Stynx.app"
}

install_linux() {
  case "$(uname -m)" in
    x86_64 | amd64) pattern='_(amd64|x86_64)\.AppImage$' ;;
    *) fail "the desktop app is only built for x86_64 Linux. Use STYNX_SKIP_APP=1 to install the CLI only" ;;
  esac
  found=$(find_asset "$pattern")
  [ -n "$found" ] || fail "no Linux build found on GitHub Releases"
  version=${found%% *}; url=${found#* }

  data="${XDG_DATA_HOME:-$HOME/.local/share}"
  bin="$HOME/.local/bin"
  mkdir -p "$data/stynx" "$bin" "$data/applications" "$data/icons/hicolor/512x512/apps"

  download "$url" "$TMP/Stynx.AppImage"
  step "Installing Stynx $version"
  mv "$TMP/Stynx.AppImage" "$data/stynx/Stynx.AppImage"
  chmod +x "$data/stynx/Stynx.AppImage"
  ln -sf "$data/stynx/Stynx.AppImage" "$bin/stynx-desktop"
  curl -fsSL "$ICON_URL" -o "$data/icons/hicolor/512x512/apps/stynx.png" 2>/dev/null || true

  cat > "$data/applications/stynx.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=Stynx
Comment=AI coding agent and desktop IDE
Exec=$data/stynx/Stynx.AppImage %U
Icon=stynx
Terminal=false
Categories=Development;IDE;
StartupWMClass=Stynx
EOF
  command -v update-desktop-database >/dev/null 2>&1 && update-desktop-database "$data/applications" >/dev/null 2>&1 || true
  done_ "Stynx $version installed. Open it from your app launcher or run stynx-desktop"

  case ":$PATH:" in
    *":$bin:"*) ;;
    *) say "${DIM}Add $bin to your PATH to run stynx-desktop from a terminal.${RESET}" ;;
  esac
}

install_cli() {
  if command -v stynx >/dev/null 2>&1; then
    done_ "The stynx CLI is already installed ($(command -v stynx))"
    return
  fi
  if ! command -v cargo >/dev/null 2>&1; then
    say "${DIM}Skipped the stynx CLI: cargo was not found. Install Rust from https://rustup.rs, then run: cargo install stynx-code${RESET}"
    return
  fi
  step "Installing the stynx CLI with cargo (this compiles from source and can take a few minutes)"
  cargo install --locked stynx-code || cargo install stynx-code || fail "cargo install stynx-code failed"
  done_ "The stynx CLI is installed. Run: stynx"
}

say "${BOLD}Stynx installer${RESET}"

os=$(uname -s)
if [ "${STYNX_SKIP_APP:-0}" != 1 ]; then
  case "$os" in
    Darwin) install_mac ;;
    Linux) install_linux ;;
    *) fail "unsupported system: $os. On Windows, run: irm https://stynx.app/install.ps1 | iex" ;;
  esac
fi

[ "${STYNX_SKIP_CLI:-0}" = 1 ] || install_cli

say ""
done_ "All done. Run this command again at any time to update."
