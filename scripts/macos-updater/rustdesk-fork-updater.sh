#!/bin/bash
# Checks GitHub Releases of the lbrsilva/rustdesk fork and installs the newest
# signed DMG on Apple Silicon. Used by the app's Update button and by a
# LaunchAgent that runs every 15 minutes.
set -euo pipefail

REPO="${RUSTDESK_FORK_REPO:-lbrsilva/rustdesk}"
APP="${RUSTDESK_APP:-/Applications/RustDesk.app}"
APPLICATIONS_DIR="$(dirname "$APP")"
APP_NAME="$(basename "$APP")"
SUPPORT_DIR="$HOME/Library/Application Support/RustDeskForkUpdater"
STATUS_FILE="$SUPPORT_DIR/status"
INSTALLED_TAG_FILE="$SUPPORT_DIR/installed-tag"
LOG_FILE="$HOME/Library/Logs/rustdesk-fork-updater.log"
PINNED_FINGERPRINT="${RUSTDESK_FORK_CERT_SHA256:-E2:F5:78:6A:84:6D:6D:67:13:7A:71:B7:86:CC:EE:7D:86:00:78:2C:FD:96:12:8F:22:FA:4E:70:43:CA:FD:D9}"

LATEST_TAG=""
ASSET_NAME=""
ASSET_URL=""
ASSET_DIGEST=""
INSTALLED_TAG=""
UPDATE_AVAILABLE="no"

log() {
  mkdir -p "$(dirname "$LOG_FILE")" 2>/dev/null || true
  printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG_FILE" 2>/dev/null || true
  if [ "${QUIET:-0}" != "1" ]; then
    printf '%s\n' "$*"
  fi
}

die() {
  log "error: $*"
  exit 1
}

tag_key() {
  local t="$1"
  [[ "$t" =~ ^v?([0-9]+)\.([0-9]+)\.([0-9]+)-luka([0-9]+)$ ]] || return 1
  printf '%s %s %s %s' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}" "${BASH_REMATCH[4]}"
}

is_newer() {
  local candidate installed
  candidate="$(tag_key "$1" 2>/dev/null)" || return 1
  installed="$(tag_key "$2" 2>/dev/null)" || installed="0 0 0 0"
  local i x y
  for i in 1 2 3 4; do
    x="$(printf '%s' "$candidate" | cut -d' ' -f"$i")"
    y="$(printf '%s' "$installed" | cut -d' ' -f"$i")"
    if [ "$x" -gt "$y" ]; then return 0; fi
    if [ "$x" -lt "$y" ]; then return 1; fi
  done
  return 1
}

read_installed_tag() {
  local tag=""
  local plist="$APP/Contents/Info.plist"
  if [ -f "$plist" ]; then
    tag="$(/usr/libexec/PlistBuddy -c 'Print :RustDeskForkTag' "$plist" 2>/dev/null || true)"
    if [ -z "$tag" ]; then
      local ver
      ver="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist" 2>/dev/null || true)"
      [ -n "$ver" ] && tag="v${ver}-luka0"
    fi
  fi
  if [ -z "$tag" ] && [ -f "$INSTALLED_TAG_FILE" ]; then
    tag="$(cat "$INSTALLED_TAG_FILE")"
  fi
  printf '%s' "$tag"
}

write_status() {
  mkdir -p "$SUPPORT_DIR"
  {
    printf 'installed=%s\n' "$1"
    printf 'latest=%s\n' "$2"
    printf 'update_available=%s\n' "$3"
    printf 'checked_at=%s\n' "$(date -u '+%Y-%m-%dT%H:%M:%SZ')"
  } > "$STATUS_FILE.tmp"
  mv "$STATUS_FILE.tmp" "$STATUS_FILE"
}

fetch_latest() {
  mkdir -p "$SUPPORT_DIR"
  local json="$SUPPORT_DIR/latest-release.json"
  curl -fsSL --retry 3 --connect-timeout 15 -H 'Accept: application/vnd.github+json' \
    "https://api.github.com/repos/${REPO}/releases/latest" -o "$json" || return 1
  LATEST_TAG="$(plutil -extract tag_name raw "$json" 2>/dev/null || true)"
  ASSET_NAME=""
  ASSET_URL=""
  ASSET_DIGEST=""
  local i=0 name
  while [ "$i" -lt 50 ]; do
    name="$(plutil -extract "assets.${i}.name" raw "$json" 2>/dev/null || true)"
    [ -n "$name" ] || break
    case "$name" in
      rustdesk-*-aarch64.dmg)
        ASSET_NAME="$name"
        ASSET_URL="$(plutil -extract "assets.${i}.browser_download_url" raw "$json" 2>/dev/null || true)"
        ASSET_DIGEST="$(plutil -extract "assets.${i}.digest" raw "$json" 2>/dev/null || true)"
        break
        ;;
    esac
    i=$((i + 1))
  done
  [ -n "$LATEST_TAG" ]
}

check_updates() {
  INSTALLED_TAG="$(read_installed_tag)"
  if ! fetch_latest; then
    log "could not fetch latest release from $REPO"
    return 1
  fi
  UPDATE_AVAILABLE="no"
  if is_newer "$LATEST_TAG" "$INSTALLED_TAG"; then
    if [ -n "$ASSET_URL" ]; then
      UPDATE_AVAILABLE="yes"
    else
      log "release $LATEST_TAG has no matching dmg asset yet"
    fi
  fi
  write_status "$INSTALLED_TAG" "$LATEST_TAG" "$UPDATE_AVAILABLE"
  log "installed=${INSTALLED_TAG:-none} latest=$LATEST_TAG update_available=$UPDATE_AVAILABLE"
}

install_latest() {
  check_updates || die "could not check for updates"
  if [ "$UPDATE_AVAILABLE" != "yes" ]; then
    log "already up to date (${INSTALLED_TAG:-unknown})"
    return 0
  fi
  [ -n "$ASSET_URL" ] || die "release $LATEST_TAG has no aarch64 dmg asset"

  local work dmg mnt
  work="$(mktemp -d "${TMPDIR:-/tmp}/rustdesk-fork-update.XXXXXX")"
  dmg="$work/$ASSET_NAME"
  mnt="$work/mnt"
  mkdir -p "$mnt"
  trap 'hdiutil detach "$mnt" >/dev/null 2>&1 || true; rm -rf "$work"' EXIT

  log "downloading $ASSET_NAME from $LATEST_TAG"
  curl -fsSL --retry 3 --connect-timeout 15 -o "$dmg" "$ASSET_URL" || die "download failed"

  case "$ASSET_DIGEST" in
    sha256:*)
      local expected actual
      expected="${ASSET_DIGEST#sha256:}"
      actual="$(shasum -a 256 "$dmg" | awk '{print $1}')"
      [ "$expected" = "$actual" ] || die "sha256 mismatch for $ASSET_NAME"
      log "sha256 ok"
      ;;
    *)
      log "warning: release asset has no digest; relying on code signature pin"
      ;;
  esac

  hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$dmg" >/dev/null || die "could not mount dmg"
  local new_app="$mnt/$APP_NAME"
  [ -d "$new_app" ] || die "dmg does not contain $APP_NAME"

  codesign --verify --deep --strict "$new_app" 2>/dev/null || die "signature verification failed"
  codesign -d "--extract-certificates=$work/cert-" "$new_app" >/dev/null 2>&1 || die "could not extract signing certificate"
  [ -f "$work/cert-0" ] || die "no signing certificate in $APP_NAME"
  local fp
  fp="$(openssl x509 -inform DER -in "$work/cert-0" -noout -fingerprint -sha256 2>/dev/null | sed 's/^.*=//')"
  [ "$fp" = "$PINNED_FINGERPRINT" ] || die "unexpected signer certificate: $fp"

  local tag_in_plist
  tag_in_plist="$(/usr/libexec/PlistBuddy -c 'Print :RustDeskForkTag' "$new_app/Contents/Info.plist" 2>/dev/null || true)"
  [ "$tag_in_plist" = "$LATEST_TAG" ] || die "app tag '$tag_in_plist' does not match release '$LATEST_TAG'"
  log "signature ok, installing $LATEST_TAG"

  local staging old
  staging="$APPLICATIONS_DIR/.${APP_NAME}.new.$$"
  old="$APPLICATIONS_DIR/.${APP_NAME}.old.$$"
  rm -rf "$staging" "$old"
  ditto "$new_app" "$staging" || die "could not copy app to $APPLICATIONS_DIR"
  hdiutil detach "$mnt" >/dev/null 2>&1 || true

  if [ -d "$APP" ]; then
    mv "$APP" "$old" || { rm -rf "$staging"; die "could not move the current app"; }
  fi
  if ! mv "$staging" "$APP"; then
    [ -d "$old" ] && mv "$old" "$APP" 2>/dev/null || true
    die "could not install the new app"
  fi
  rm -rf "$old"

  mkdir -p "$SUPPORT_DIR"
  printf '%s\n' "$LATEST_TAG" > "$INSTALLED_TAG_FILE"
  local uid
  uid="$(id -u)"
  if launchctl print "gui/$uid/com.carriez.RustDesk_server" >/dev/null 2>&1; then
    launchctl kickstart -k "gui/$uid/com.carriez.RustDesk_server" >/dev/null 2>&1 || true
  else
    pkill -f "Contents/MacOS/RustDesk --server" >/dev/null 2>&1 || true
  fi
  write_status "$LATEST_TAG" "$LATEST_TAG" "no"
  osascript -e "display notification \"RustDesk atualizado para ${LATEST_TAG}\" with title \"RustDesk Fork\"" >/dev/null 2>&1 || true
  log "installed $LATEST_TAG; reopen RustDesk to use the new version"
}

usage() {
  cat <<EOF
Usage: $0 [check|install|auto]

  check    Fetch the latest fork release and write the status file
  install  Download, verify and install the newest release if available
  auto     Quiet check + install (used by the LaunchAgent)
EOF
}

cmd="${1:-auto}"
case "$cmd" in
  check|status)
    check_updates || exit 1
    cat "$STATUS_FILE"
    ;;
  install)
    install_latest
    ;;
  auto|update)
    QUIET="${QUIET:-1}"
    check_updates || exit 0
    if [ "$UPDATE_AVAILABLE" = "yes" ]; then
      install_latest
    fi
    ;;
  help|-h|--help)
    usage
    ;;
  *)
    usage >&2
    exit 2
    ;;
esac
