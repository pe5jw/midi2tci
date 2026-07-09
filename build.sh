#!/usr/bin/env bash
# build.sh - bouwt midi2tci op Linux/macOS
# Vereisten: go, git, gcc, librtmidi-dev
set -euo pipefail

MIDI2TCI_REPO="https://github.com/ftl/midi2tci.git"
TCI_REPO="https://github.com/ftl/tci.git"
TCI_TAG="v0.3.1"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="${1:-$SCRIPT_DIR/bin}"
SRC_DIR="$SCRIPT_DIR/src"

step() { echo ""; echo ">>> $1"; }
ok()   { echo "    OK: $1"; }

step "Stap 1 / 4 - Broncode ophalen"
mkdir -p "$SRC_DIR"

if [ -d "$SRC_DIR/midi2tci/.git" ]; then
    echo "    midi2tci al aanwezig, git pull..."
    git -C "$SRC_DIR/midi2tci" pull --ff-only
else
    echo "    git clone midi2tci..."
    git clone "$MIDI2TCI_REPO" "$SRC_DIR/midi2tci"
    ok "midi2tci gekloned"
fi

if [ -d "$SRC_DIR/tci-patched/.git" ]; then
    echo "    tci-patched al aanwezig, bijwerken naar $TCI_TAG..."
    git -C "$SRC_DIR/tci-patched" fetch --tags
    git -C "$SRC_DIR/tci-patched" checkout "$TCI_TAG"
    ok "tci bijgewerkt naar $TCI_TAG"
else
    echo "    git clone tci $TCI_TAG..."
    git clone --depth 1 --branch "$TCI_TAG" "$TCI_REPO" "$SRC_DIR/tci-patched"
    ok "tci gekloned"
fi

step "Stap 2 / 4 - Patches toepassen"

apply_patch() {
    local patch="$1"
    local dir="$2"
    local name="$3"
    if [ ! -f "$patch" ]; then echo "    Patch niet gevonden: $patch"; return; fi
    if git -C "$dir" apply --check "$patch" 2>/dev/null; then
        git -C "$dir" apply "$patch"
        ok "Patch toegepast: $name"
    elif git -C "$dir" apply --check --reverse "$patch" 2>/dev/null; then
        echo "    Al eerder toegepast: $name"
    else
        echo "    WAARSCHUWING: Conflict bij patch $name - handmatig controleren"
    fi
}

apply_patch "$SCRIPT_DIR/patches/tci-notify-fix.patch"  "$SRC_DIR/tci-patched" "tci-notify-fix"
apply_patch "$SCRIPT_DIR/patches/midi2tci.patch"         "$SRC_DIR/midi2tci"   "midi2tci"

step "Stap 3 / 4 - go.mod replace instellen"
cd "$SRC_DIR/midi2tci"
go mod edit -replace "github.com/ftl/tci=$SRC_DIR/tci-patched"
ok "replace directive ingesteld"

step "Stap 4 / 4 - Bouwen"
mkdir -p "$OUTPUT_DIR"
OUTPUT_EXE="$OUTPUT_DIR/midi2tci"

export CGO_ENABLED=1
go build -v -ldflags "-X github.com/ftl/midi2tci/cmd.version=v0.1.1" -o "$OUTPUT_EXE" .
ok "Gecompileerd: $OUTPUT_EXE"

if [ ! -f "$OUTPUT_DIR/config.json" ]; then
    cp "$SCRIPT_DIR/config.example.json" "$OUTPUT_DIR/config.json"
    echo "    config.example.json gekopieerd als config.json"
fi

echo ""
echo "=== Klaar! ==="
echo "  Uitvoerbaar: $OUTPUT_EXE"
GUI_SRC="$SCRIPT_DIR/midi2tci-config-gui.html"
GUI_DEST="$OUTPUT_DIR/midi2tci-config-gui.html"
if [ -f "$GUI_SRC" ]; then
    cp "$GUI_SRC" "$GUI_DEST"
    ok "Configurator gekopieerd: $GUI_DEST"
fi

echo "  Uitvoerbaar : $OUTPUT_EXE"
echo "  Configurator: $GUI_DEST"
echo "  Starten     : ./midi2tci --config config.json"
