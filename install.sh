#!/usr/bin/env bash
# Install COBRA Command for the current user (no root needed).
#   ./install.sh               link the app, the `cobra` command, helpers and desktop entries
#   ./install.sh --with-link   also install the cobra-link systemd user services (stay off until `cobra-link on`)
set -euo pipefail
SRC="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
DEST="$DATA/hud-command"
BIN="$HOME/.local/bin"

if [ "$SRC" != "$(readlink -f "$DEST" 2>/dev/null || true)" ]; then
  if [ -e "$DEST" ] && [ ! -L "$DEST" ]; then
    echo "$DEST already exists (not a link). Move it away first." >&2; exit 1
  fi
  mkdir -p "$DATA"; ln -sfn "$SRC" "$DEST"
fi

mkdir -p "$BIN" "$DATA/applications"
chmod +x "$SRC/app.py" "$SRC"/bin/*
ln -sf "$DEST/app.py" "$BIN/cobra"
for f in "$SRC"/bin/*; do ln -sf "$DEST/bin/$(basename "$f")" "$BIN/$(basename "$f")"; done
for f in "$SRC"/desktop/*.desktop; do sed "s#@BIN@#$BIN#g" "$f" > "$DATA/applications/$(basename "$f")"; done

if [ "${1:-}" = "--with-link" ]; then
  mkdir -p "$HOME/.config/systemd/user"
  cp "$SRC"/systemd/*.service "$HOME/.config/systemd/user/"
  systemctl --user daemon-reload || true
  echo "cobra-link services installed (off). Turn on with: cobra-link on"
fi

command -v ollama >/dev/null || echo "note: install Ollama for the local AI (https://ollama.com), then: ollama pull qwen3.5:2b"
echo "Installed. Run: cobra   (bind Meta+Space to 'cobra' and autostart 'cobra --hidden')"
