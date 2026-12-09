#!/usr/bin/env bash
# install.sh: build STTBar.app from this checkout, install it and start it at login.
# The app keeps its settings in its own container; this script never touches them.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLIST="$HOME/Library/LaunchAgents/de.projectmakers.sttbar.plist"
# Where releases before the native app kept their shell tools and config.
LEGACY_DIR="$HOME/.local/share/stt"
ZSHRC="$HOME/.zshrc"

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
NC='\033[0m'

info()  { echo -e "${GREEN}[OK]${NC} $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1" >&2; }

install() {
    echo "=== STTBar Installer ==="
    echo ""

    if ! command -v swift >/dev/null 2>&1; then
        error "Swift toolchain not found. Install Xcode 16 or later, or download the release:"
        echo "  https://github.com/ProjectMakersDE/STTBar/releases/latest"
        exit 1
    fi

    # Prefer /Applications (the standard location the macOS file pickers, e.g.
    # the Accessibility "+" dialog, open by default) when it is writable;
    # otherwise fall back to the per-user ~/Applications.
    local app_dest="/Applications"
    [[ -w "$app_dest" ]] || app_dest="$HOME/Applications"

    info "Building STTBar.app -> $app_dest …"
    bash "$SCRIPT_DIR/macos-app/build-app.sh" "$app_dest"
    local app_path="$app_dest/STTBar.app"

    mkdir -p "$(dirname "$PLIST")"
    cat > "$PLIST" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>de.projectmakers.sttbar</string>
  <key>ProgramArguments</key><array>
    <string>$app_path/Contents/MacOS/STTBar</string>
  </array>
  <!-- Deliberately no STT_INSTALL_DIR: the app is sandboxed, so it keeps its
       config in its own container. Pointing it at another folder made every
       login start read a path the sandbox denies, and the config silently
       fell back to defaults (localhost whisper URL). -->
  <key>RunAtLoad</key><true/>
  <!-- Restart after crashes only. An unconditional KeepAlive would also undo
       a clean "Quit STTBar" (and fight the app's single-instance guard). -->
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
</dict></plist>
PL
    launchctl unload "$PLIST" 2>/dev/null || true
    launchctl load "$PLIST" 2>/dev/null || true
    info "STTBar.app installed to $app_dest and started."

    echo ""
    echo "=============================================================="
    echo "  WHAT'S NEXT"
    echo "=============================================================="
    echo ""
    echo "  The setup assistant opens on first launch and walks you through:"
    echo "    1. Where to transcribe: on this Mac (default, offline) or on a"
    echo "       Whisper server of your own."
    echo "    2. Permissions: Microphone (required) and Accessibility"
    echo "       (recommended, pastes the text into the focused field)."
    echo "    3. The one-time model download, or your server address."
    echo "    4. Optional: an LLM that cleans up the text. Without one,"
    echo "       STTBar inserts the transcript as is."
    echo ""
    echo "  Change anything later: menu bar mic icon -> 'Settings…'"
    echo "  ('Einstellungen…') for servers, models, prompts, shortcuts"
    echo "  and the HUD position."
    echo ""
    echo "  Hotkeys:  Cmd+Shift+Space   LLM with the active prompt"
    echo "            Ctrl+Shift+Space  raw transcript, never uses the LLM"
    echo "            Shift+Option+Spc  LLM with the second prompt,"
    echo "                              e.g. a translation"
    echo ""
    echo "  Auto-start: STTBar starts at login via LaunchAgent de.projectmakers.sttbar."
    echo ""
    if [[ -d "$LEGACY_DIR" ]]; then
        warn "$LEGACY_DIR is left over from the retired shell tools."
        echo "  STTBar.app does not use it. '$0 --uninstall' removes it"
        echo "  together with the app; your app settings stay either way."
    fi
}

uninstall() {
    echo "=== STTBar Uninstaller ==="

    if [[ -f "$PLIST" ]]; then
        launchctl unload "$PLIST" 2>/dev/null || true
        rm -f "$PLIST"
        info "Removed STTBar LaunchAgent"
    fi
    for app in "/Applications/STTBar.app" "$HOME/Applications/STTBar.app"; do
        if [[ -d "$app" ]]; then
            rm -rf "$app"
            info "Removed $app"
        fi
    done

    # Leftovers of the retired shell tools: their folder and the line that
    # loaded the zsh widget.
    if [[ -f "$ZSHRC" ]] && grep -qF "$LEGACY_DIR/stt.zsh" "$ZSHRC"; then
        sed -i '' "\|$LEGACY_DIR/stt.zsh|d" "$ZSHRC" 2>/dev/null || true
        sed -i '' '/# STTBar - Speech to Text/d' "$ZSHRC" 2>/dev/null || true
        info "Removed the zsh widget line from $ZSHRC"
    fi
    if [[ -d "$LEGACY_DIR" ]]; then
        rm -rf "$LEGACY_DIR"
        info "Removed $LEGACY_DIR"
    fi

    echo ""
    info "Uninstall complete."
    echo "  Your settings, prompts and downloaded models are kept in"
    echo "  ~/Library/Containers/de.projectmakers.sttbar. Delete that folder"
    echo "  to remove them as well."
}

if [[ "$(uname -s)" != "Darwin" ]]; then
    error "STTBar is a macOS app."
    exit 1
fi

case "${1:-}" in
    --uninstall|-u)
        uninstall
        ;;
    --help|-h)
        echo "Usage: $0 [--uninstall]"
        echo ""
        echo "  (no args)    Build and install STTBar.app"
        echo "  --uninstall  Remove STTBar.app and its LaunchAgent"
        ;;
    *)
        install
        ;;
esac
