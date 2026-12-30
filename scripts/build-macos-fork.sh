#!/usr/bin/env bash
# Builds and signs the macOS arm64 RustDesk fork DMG.
# Mirrors the build-macos-arm64 job in .github/workflows/build-macos-fork.yml.
set -euo pipefail

VERSION="${VERSION:-}"
MAC_RUST_VERSION="${MAC_RUST_VERSION:-1.81}"
FLUTTER_VERSION="${FLUTTER_MACOS_ARM_VERSION:-3.44.9}"
VCPKG_COMMIT_ID="${VCPKG_COMMIT_ID:-9e593bb18ea69cc5095e012465dcd675a822ed0d}"
BRIDGE_RUST_VERSION="${BRIDGE_RUST_VERSION:-1.75}"
BRIDGE_CODEGEN_VERSION="${BRIDGE_CODEGEN_VERSION:-1.80.1}"
BRIDGE_CARGO_EXPAND_VERSION="${BRIDGE_CARGO_EXPAND_VERSION:-1.0.95}"
MIN_MACOS_VERSION="${MIN_MACOS_VERSION:-12.3}"
SIGN_IDENTITY="${SIGN_IDENTITY:-RustDesk Fork Signer}"
APP="flutter/build/macos/Build/Products/Release/RustDesk.app"
FLUTTER_DIR="${FLUTTER_DIR:-$HOME/flutter}"
VCPKG_DIR="${VCPKG_DIR:-$HOME/vcpkg}"

export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_INSTALL_CLEANUP=1

log() { printf '\n==> %s\n' "$*"; }
die() { printf 'error: %s\n' "$*" >&2; exit 1; }

run_root() {
  if sudo -n true 2>/dev/null; then
    sudo "$@"
  else
    printf '%s\n' "${SUDO_PASSWORD:-admin}" | sudo -S -p '' "$@"
  fi
}

preflight_signing() {
  local work keychain kc_pass dr dummy
  work="$(mktemp -d)"
  keychain="$work/signing.keychain-db"
  kc_pass="$(openssl rand -hex 24)"
  printf '%s' "$p12_b64" | openssl base64 -d -A -out "$work/signing.p12"
  openssl pkcs12 -in "$work/signing.p12" -noout -passin "pass:$p12_pass" 2>/dev/null \
    || { rm -rf "$work"; die "MACOS_SIGNING_P12_PASSWORD does not match MACOS_SIGNING_P12"; }
  openssl pkcs12 -in "$work/signing.p12" -clcerts -nokeys -passin "pass:$p12_pass" -out "$work/cert.pem" 2>/dev/null \
    || { rm -rf "$work"; die "could not read certificate from MACOS_SIGNING_P12"; }
  security create-keychain -p "$kc_pass" "$keychain" \
    || { rm -rf "$work"; die "security create-keychain failed"; }
  security set-keychain-settings -lut 21600 "$keychain" >/dev/null 2>&1 || true
  security unlock-keychain -p "$kc_pass" "$keychain" \
    || { rm -rf "$work"; die "security unlock-keychain failed"; }
  security import "$work/signing.p12" -k "$keychain" -P "$p12_pass" -T /usr/bin/codesign -A \
    || { rm -rf "$work"; die "security import failed"; }
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$kc_pass" "$keychain" >/dev/null 2>&1 || true
  run_root security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain "$work/cert.pem" \
    || { rm -rf "$work"; die "could not trust signing certificate (sudo/trust failed)"; }
  security find-identity -v -p codesigning "$keychain" | grep -F "$SIGN_IDENTITY" >/dev/null \
    || { rm -rf "$work"; die "signing identity not valid after import"; }
  dummy="$work/dummy"
  cp /usr/bin/true "$dummy"
  codesign --force --sign "$SIGN_IDENTITY" --keychain "$keychain" "$dummy" \
    || { rm -rf "$work"; die "codesign preflight failed"; }
  dr="$(codesign -d -r - "$dummy" 2>&1 | tail -n 1 || true)"
  case "$dr" in
    *certificate*) ;;
    *) rm -rf "$work"; die "preflight unexpected requirement: $dr" ;;
  esac
  rm -rf "$work"
  log "Signing preflight ok"
}

[ "$(uname -s)" = "Darwin" ] || die "macOS only"
[ "$(uname -m)" = "arm64" ] || die "arm64 only"
cd "$(git rev-parse --show-toplevel)"

TAG="${CM_TAG:-$(git describe --tags --exact-match 2>/dev/null || true)}"
if [ -z "$VERSION" ]; then
  if [ -n "$TAG" ]; then
    VERSION="${TAG#v}"
    VERSION="${VERSION%%-*}"
  else
    VERSION="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' Cargo.toml | head -n1)"
  fi
fi
[ -n "$VERSION" ] || die "could not determine VERSION"
DMG="rustdesk-${VERSION}-aarch64.dmg"
log "Version $VERSION${TAG:+ (tag $TAG)}"

if [ -n "${MACOS_SIGNING_P12:-}" ]; then
  [ -n "${MACOS_SIGNING_P12_PASSWORD:-}" ] || die "MACOS_SIGNING_P12_PASSWORD not set"
  p12_b64="$(printf '%s' "$MACOS_SIGNING_P12" | tr -d '[:space:]')"
  p12_pass="$(printf '%s' "$MACOS_SIGNING_P12_PASSWORD" | tr -d '[:space:]')"
  preflight_signing
fi

log "Installing build tools"
brew install pkg-config gnu-sed cmake ninja
if ! command -v pod >/dev/null 2>&1; then
  brew install cocoapods
fi
export PATH="$(brew --prefix gnu-sed)/libexec/gnubin:$PATH"

NASM_DIR="$HOME/.cache/rustdesk-build/nasm-2.16.03"
if [ ! -x "$NASM_DIR/nasm" ]; then
  log "Installing NASM 2.16.03"
  mkdir -p "$(dirname "$NASM_DIR")"
  curl -fsSL -o "$HOME/.cache/rustdesk-build/nasm-2.16.03-macosx.zip" \
    https://www.nasm.us/pub/nasm/releasebuilds/2.16.03/macosx/nasm-2.16.03-macosx.zip
  echo "0d29bcd8a5fc617333f4549c7c1f93d1866a4a0915c40359e0a8585bb1a5aa75  $HOME/.cache/rustdesk-build/nasm-2.16.03-macosx.zip" | shasum -a 256 -c -
  unzip -oq "$HOME/.cache/rustdesk-build/nasm-2.16.03-macosx.zip" -d "$HOME/.cache/rustdesk-build"
fi
export PATH="$NASM_DIR:$PATH"
nasm --version

log "Installing Flutter $FLUTTER_VERSION"
if [ ! -x "$FLUTTER_DIR/bin/flutter" ]; then
  git clone --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$FLUTTER_DIR"
fi
export PATH="$FLUTTER_DIR/bin:$PATH"
flutter config --no-enable-swift-package-manager
sed -i -e 's/_setFramesEnabledState(false);/\/\/_setFramesEnabledState(false);/g' \
  "$FLUTTER_DIR/packages/flutter/lib/src/scheduler/binding.dart"

log "Checking out submodules and patching sources for Flutter 3.44"
git submodule update --init --recursive
bash .github/patches/apply_flutter_3.44_source_patches.sh
(cd flutter && flutter pub get --enforce-lockfile)

log "Installing Rust $MAC_RUST_VERSION"
if [ ! -x "$HOME/.cargo/bin/rustup" ]; then
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y --default-toolchain "$MAC_RUST_VERSION" --profile minimal
fi
export PATH="$HOME/.cargo/bin:$PATH"
rustup toolchain install "$MAC_RUST_VERSION" --profile minimal --target aarch64-apple-darwin --component rustfmt
rustup default "$MAC_RUST_VERSION"

log "Generating flutter-rust bridge"
rustup toolchain install "$BRIDGE_RUST_VERSION" --profile minimal --component rustfmt
cargo +"$BRIDGE_RUST_VERSION" install cargo-expand --version "$BRIDGE_CARGO_EXPAND_VERSION" --locked
cargo +"$BRIDGE_RUST_VERSION" install flutter_rust_bridge_codegen --version "$BRIDGE_CODEGEN_VERSION" --features uuid --locked
"$HOME/.cargo/bin/flutter_rust_bridge_codegen" \
  --rust-input ./src/flutter_ffi.rs \
  --dart-output ./flutter/lib/generated_bridge.dart \
  --c-output ./flutter/macos/Runner/bridge_generated.h
cp ./flutter/macos/Runner/bridge_generated.h ./flutter/ios/Runner/bridge_generated.h

log "Installing vcpkg dependencies"
export VCPKG_ROOT="$VCPKG_DIR"
if [ ! -d "$VCPKG_ROOT/.git" ]; then
  git clone https://github.com/microsoft/vcpkg.git "$VCPKG_ROOT"
fi
git -C "$VCPKG_ROOT" checkout "$VCPKG_COMMIT_ID"
if [ ! -x "$VCPKG_ROOT/vcpkg" ]; then
  "$VCPKG_ROOT/bootstrap-vcpkg.sh" -disableMetrics
fi
"$VCPKG_ROOT/vcpkg" install --x-install-root="$VCPKG_ROOT/installed"

log "Building RustDesk"
CARGO_VERSION="$(sed -n 's/^version *= *"\([^"]*\)".*/\1/p' Cargo.toml | head -n1)"
if [ -n "$CARGO_VERSION" ] && [ "$CARGO_VERSION" != "$VERSION" ]; then
  log "Overriding app version: $CARGO_VERSION -> $VERSION"
  perl -0pi -e 's/^version\s*=\s*"[^"]*"/version = "'"$VERSION"'"/m' Cargo.toml
  perl -0pi -e 's/(name = "rustdesk"\nversion = )"[^"]*"/$1"'"$VERSION"'"/' Cargo.lock
  perl -0pi -e 's/^version:\s*[0-9]+\.[0-9]+\.[0-9]+/version: '"$VERSION"'/m' flutter/pubspec.yaml
fi
sed -i -e "s/MACOSX_DEPLOYMENT_TARGET\=[0-9]*.[0-9]*/MACOSX_DEPLOYMENT_TARGET=${MIN_MACOS_VERSION}/" build.py || true
sed -i -e "s/platform :osx, '.*'/platform :osx, '${MIN_MACOS_VERSION}'/" flutter/macos/Podfile || true
MIN_MACOS_VERSION="$MIN_MACOS_VERSION" perl -0pi -e 'BEGIN { $min = $ENV{"MIN_MACOS_VERSION"}; } s/(flutter_additional_macos_build_settings\(target\)\n)/$1    target.build_configurations.each do |config|\n      config.build_settings["MACOSX_DEPLOYMENT_TARGET"] = "$min"\n    end\n/ if !/MACOSX_DEPLOYMENT_TARGET/;' flutter/macos/Podfile
flutter precache --macos
(cd flutter/macos && pod install)
sed -i -e "s/osx_minimum_system_version = \"[0-9]*.[0-9]*\"/osx_minimum_system_version = \"${MIN_MACOS_VERSION}\"/" Cargo.toml || true
sed -i -e "s/MACOSX_DEPLOYMENT_TARGET = [0-9]*.[0-9]*;/MACOSX_DEPLOYMENT_TARGET = ${MIN_MACOS_VERSION};/" flutter/macos/Runner.xcodeproj/project.pbxproj || true
export MACOSX_DEPLOYMENT_TARGET="$MIN_MACOS_VERSION"
./build.py --flutter --hwcodec --unix-file-copy-paste --screencapturekit

if [ -n "$TAG" ]; then
  /usr/libexec/PlistBuddy -c "Add :RustDeskForkTag string $TAG" "$APP/Contents/Info.plist" 2>/dev/null || \
    /usr/libexec/PlistBuddy -c "Set :RustDeskForkTag $TAG" "$APP/Contents/Info.plist"
fi
if [ -f scripts/macos-updater/rustdesk-fork-updater.sh ]; then
  install -m 755 scripts/macos-updater/rustdesk-fork-updater.sh "$APP/Contents/Resources/rustdesk-fork-updater.sh"
fi

log "Signing app bundle"
if [ -z "${MACOS_SIGNING_P12:-}" ]; then
  echo "MACOS_SIGNING_P12 not set; signing ad-hoc"
  codesign --force --deep --sign - "$APP"
else
  [ -n "${MACOS_SIGNING_P12_PASSWORD:-}" ] || die "MACOS_SIGNING_P12_PASSWORD not set"
  p12_b64="$(printf '%s' "$MACOS_SIGNING_P12" | tr -d '[:space:]')"
  p12_pass="$(printf '%s' "$MACOS_SIGNING_P12_PASSWORD" | tr -d '[:space:]')"
  WORK_DIR="$(mktemp -d)"
  KEYCHAIN="$WORK_DIR/signing.keychain-db"
  KC_PASS="$(openssl rand -hex 24)"
  printf '%s' "$p12_b64" | openssl base64 -d -A -out "$WORK_DIR/signing.p12"
  if ! openssl pkcs12 -in "$WORK_DIR/signing.p12" -noout -passin "pass:$p12_pass" 2>/dev/null; then
    die "MACOS_SIGNING_P12_PASSWORD does not match MACOS_SIGNING_P12"
  fi
  security create-keychain -p "$KC_PASS" "$KEYCHAIN"
  security set-keychain-settings -lut 21600 "$KEYCHAIN"
  security unlock-keychain -p "$KC_PASS" "$KEYCHAIN"
  security import "$WORK_DIR/signing.p12" -k "$KEYCHAIN" -P "$p12_pass" -T /usr/bin/codesign -A
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KEYCHAIN" >/dev/null
  openssl pkcs12 -in "$WORK_DIR/signing.p12" -clcerts -nokeys -passin "pass:$p12_pass" -out "$WORK_DIR/cert.pem"
  run_root security add-trusted-cert -d -r trustRoot -p codeSign -k /Library/Keychains/System.keychain "$WORK_DIR/cert.pem"
  security find-identity -v -p codesigning "$KEYCHAIN"
  rm -f "$WORK_DIR/signing.p12" "$WORK_DIR/cert.pem"
  codesign --force --deep --sign "$SIGN_IDENTITY" --keychain "$KEYCHAIN" "$APP"
fi
codesign --verify --deep --strict "$APP"
codesign -d -r - "$APP"

log "Creating $DMG"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/rustdesk-dmg.XXXXXX")"
ditto "$APP" "$STAGE/RustDesk.app"
ln -s /Applications "$STAGE/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "RustDesk" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
[ -f "$DMG" ] || die "could not create $DMG"

log "Done: $DMG"
