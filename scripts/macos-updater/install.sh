#!/bin/bash
# Installs the fork updater helper and the 15-minute LaunchAgent.
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
SUPPORT_DIR="$HOME/Library/Application Support/RustDeskForkUpdater"
AGENTS_DIR="$HOME/Library/LaunchAgents"
LABEL="com.lukaserver.rustdesk-fork-updater"
OLD_LABEL="com.lbrsilva.rustdesk-fork-updater"
PLIST="$AGENTS_DIR/$LABEL.plist"
SCRIPT="$SUPPORT_DIR/rustdesk-fork-updater.sh"
INTERVAL="${RUSTDESK_FORK_UPDATE_INTERVAL:-900}"
GUI_DOMAIN="gui/$(id -u)"

say() { printf '%s\n' "$*"; }

if [ "${1:-}" = "uninstall" ]; then
  launchctl bootout "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1 || true
  launchctl bootout "$GUI_DOMAIN/$OLD_LABEL" >/dev/null 2>&1 || true
  rm -f "$PLIST" "$AGENTS_DIR/$OLD_LABEL.plist"
  say "Removed LaunchAgent $LABEL"
  exit 0
fi

mkdir -p "$SUPPORT_DIR" "$AGENTS_DIR"
install -m 755 "$SRC_DIR/rustdesk-fork-updater.sh" "$SCRIPT"
install -m 755 "$SRC_DIR/install.sh" "$SUPPORT_DIR/install.sh"

cat > "$PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SCRIPT</string>
        <string>auto</string>
    </array>
    <key>StartInterval</key>
    <integer>$INTERVAL</integer>
    <key>RunAtLoad</key>
    <true/>
    <key>StandardOutPath</key>
    <string>/dev/null</string>
    <key>StandardErrorPath</key>
    <string>/dev/null</string>
</dict>
</plist>
PLIST

if [ "$LABEL" != "$OLD_LABEL" ]; then
  launchctl bootout "$GUI_DOMAIN/$OLD_LABEL" >/dev/null 2>&1 || true
  rm -f "$AGENTS_DIR/$OLD_LABEL.plist"
fi
launchctl bootout "$GUI_DOMAIN/$LABEL" >/dev/null 2>&1 || true
launchctl bootstrap "$GUI_DOMAIN" "$PLIST"
say "Installed $SCRIPT"
say "Loaded $LABEL (every ${INTERVAL}s) from $PLIST"
say "Run now: /bin/bash \"$SCRIPT\" check"
