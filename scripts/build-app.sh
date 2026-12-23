#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/BattBar.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"
HELPERS_DIR="$CONTENTS_DIR/Helpers"
INSTALL_APP=false
MAKE_DMG=false
APP_VERSION="${BATTBAR_VERSION:-}"
BUILD_NUMBER="${GITHUB_RUN_NUMBER:-}"

while [ $# -gt 0 ]; do
  case "$1" in
    --install)
      INSTALL_APP=true
      shift
      ;;
    --dmg)
      MAKE_DMG=true
      shift
      ;;
    --version)
      if [ $# -lt 2 ]; then echo "Missing value for --version" >&2; exit 1; fi
      APP_VERSION="${2#v}"
      shift 2
      ;;
    --build-number)
      if [ $# -lt 2 ]; then echo "Missing value for --build-number" >&2; exit 1; fi
      BUILD_NUMBER="$2"
      shift 2
      ;;
    *)
      echo "Unknown option: $1" >&2
      echo "Usage: $0 [--version X.Y.Z] [--build-number N] [--dmg] [--install]" >&2
      exit 1
      ;;
  esac
done

if [ -z "$APP_VERSION" ]; then
  if [ -f "$ROOT_DIR/VERSION" ]; then
    APP_VERSION="$(tr -d '[:space:]' < "$ROOT_DIR/VERSION")"
  else
    APP_VERSION="0.1.0"
  fi
fi

if [ -z "$BUILD_NUMBER" ]; then
  BUILD_NUMBER="$(git -C "$ROOT_DIR" rev-list --count HEAD 2>/dev/null || echo "1")"
fi

# Auto-select signing identity in priority order:
# 1. Explicit $BATTBAR_SIGN_IDENTITY
# 2. First valid "Developer ID Application" identity
# 3. Local fixed "BattBar Local Dev" identity
# 4. Fallback to ad-hoc "-"
DEV_CERT_NAME="BattBar Local Dev"
VALID_IDENTITIES="$(security find-identity -v -p codesigning 2>/dev/null || true)"
SIGN_MODE="adhoc"

if [ -n "${BATTBAR_SIGN_IDENTITY:-}" ]; then
  SIGN_IDENTITY="$BATTBAR_SIGN_IDENTITY"
  if [ "$SIGN_IDENTITY" = "-" ]; then
    SIGN_MODE="adhoc"
  elif printf '%s\n' "$SIGN_IDENTITY" | grep -q "Developer ID Application"; then
    SIGN_MODE="developer-id"
  else
    SIGN_MODE="local-dev"
  fi
elif DEV_ID="$(printf '%s\n' "$VALID_IDENTITIES" | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -n 1)" && [ -n "$DEV_ID" ]; then
  SIGN_IDENTITY="$DEV_ID"
  SIGN_MODE="developer-id"
elif printf '%s\n' "$VALID_IDENTITIES" | grep -q "\"$DEV_CERT_NAME\""; then
  SIGN_IDENTITY="$DEV_CERT_NAME"
  SIGN_MODE="local-dev"
else
  SIGN_IDENTITY="-"
  SIGN_MODE="adhoc"
  if security find-certificate -c "$DEV_CERT_NAME" "$HOME/Library/Keychains/login.keychain-db" >/dev/null 2>&1; then
    echo "WARNING: '$DEV_CERT_NAME' exists in login keychain but is not trusted for Code Signing." >&2
    echo "         Trust it in Keychain Access (Always Trust for Code Signing) to keep TCC permissions stable." >&2
  else
    echo "NOTE: No stable codesigning identity found; falling back to ad-hoc (-)." >&2
    echo "      Run 'bash scripts/setup-dev-cert.sh' once so rebuilds do not reset Input Monitoring." >&2
  fi
fi

cd "$ROOT_DIR"

echo "==> Building BattBar and battbar-probe (release)..."
swift build -c release --product BattBar
swift build -c release --product battbar-probe

BIN_DIR="$(swift build -c release --show-bin-path)"

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE" "$DIST_DIR/battbar-probe"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR/Protocols" "$HELPERS_DIR"

cp "$BIN_DIR/BattBar" "$MACOS_DIR/BattBar"
cp "$BIN_DIR/battbar-probe" "$HELPERS_DIR/battbar-probe"
cp "$BIN_DIR/battbar-probe" "$DIST_DIR/battbar-probe"
chmod +x "$MACOS_DIR/BattBar" "$HELPERS_DIR/battbar-probe" "$DIST_DIR/battbar-probe"

if [ -d "$ROOT_DIR/Protocols" ]; then
  cp "$ROOT_DIR/Protocols/"*.json "$RESOURCES_DIR/Protocols/"
fi
if [ -f "$ROOT_DIR/docs/AI-ADAPTATION-SKILL.md" ]; then
  cp "$ROOT_DIR/docs/AI-ADAPTATION-SKILL.md" "$RESOURCES_DIR/AI-ADAPTATION-SKILL.md"
fi

echo "==> Generating AppIcon.icns..."
ICON_WORK="$(mktemp -d)"
trap 'rm -rf "$ICON_WORK"' EXIT
ICONSET_DIR="$ICON_WORK/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"
swift "$ROOT_DIR/assets/icon/generate-icon.swift" "$ICONSET_DIR"
iconutil -c icns "$ICONSET_DIR" -o "$RESOURCES_DIR/AppIcon.icns"

cat > "$CONTENTS_DIR/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleExecutable</key>
    <string>BattBar</string>
    <key>CFBundleIdentifier</key>
    <string>com.battbar.app</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>BattBar</string>
    <key>CFBundleDisplayName</key>
    <string>BattBar</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${APP_VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSBluetoothAlwaysUsageDescription</key>
    <string>BattBar 需要蓝牙权限以按需读取 AirPods 与 BLE 配件的电量信息。</string>
</dict>
</plist>
PLIST

echo "==> Signing with identity: $SIGN_IDENTITY (mode: $SIGN_MODE)"
case "$SIGN_MODE" in
  developer-id)
    SIGN_ARGS=(--force --options runtime --timestamp --sign "$SIGN_IDENTITY")
    ;;
  local-dev)
    SIGN_ARGS=(--force --timestamp=none --sign "$SIGN_IDENTITY")
    ;;
  *)
    SIGN_ARGS=(--force --sign -)
    ;;
esac

codesign "${SIGN_ARGS[@]}" "$HELPERS_DIR/battbar-probe"
codesign "${SIGN_ARGS[@]}" "$DIST_DIR/battbar-probe"
codesign "${SIGN_ARGS[@]}" "$APP_BUNDLE"

echo "==> Designated Requirement for $APP_BUNDLE:"
codesign -dr - "$APP_BUNDLE"

echo "==> Registering with LaunchServices..."
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$APP_BUNDLE"

if [ "$MAKE_DMG" = true ]; then
  DMG_NAME="BattBar-v${APP_VERSION}.dmg"
  CLI_ZIP_NAME="battbar-probe-v${APP_VERSION}-macos.zip"
  DMG_PATH="$DIST_DIR/$DMG_NAME"
  CLI_ZIP_PATH="$DIST_DIR/$CLI_ZIP_NAME"
  SUMS_PATH="$DIST_DIR/SHA256SUMS.txt"

  echo "==> Creating DMG $DMG_PATH..."
  DMG_STAGE="$(mktemp -d)"
  cp -R "$APP_BUNDLE" "$DMG_STAGE/BattBar.app"
  ln -s /Applications "$DMG_STAGE/Applications"
  rm -f "$DMG_PATH" "$CLI_ZIP_PATH" "$SUMS_PATH"
  hdiutil create -volname "BattBar ${APP_VERSION}" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH" >/dev/null
  rm -rf "$DMG_STAGE"

  echo "==> Creating CLI archive $CLI_ZIP_PATH..."
  ditto -c -k --sequesterRsrc --keepParent "$DIST_DIR/battbar-probe" "$CLI_ZIP_PATH"

  (cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" "$CLI_ZIP_NAME" > SHA256SUMS.txt)
  echo "==> Release artifacts ready:"
  ls -lh "$DMG_PATH" "$CLI_ZIP_PATH" "$SUMS_PATH"
fi

if [ "$INSTALL_APP" = true ]; then
  echo "==> Installing to /Applications/BattBar.app..."
  rm -rf /Applications/BattBar.app
  cp -R "$APP_BUNDLE" /Applications/BattBar.app
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/BattBar.app
  echo "==> Installed: /Applications/BattBar.app"
fi

echo "==> Done: $APP_BUNDLE and $DIST_DIR/battbar-probe"
