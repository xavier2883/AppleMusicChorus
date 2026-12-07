#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
APP_NAME="AppleMusicChorus"
VERSION="${VERSION:-1.2.2}"
BUILD_NUM="${BUILD_NUM:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
UNIVERSAL=false
MAKE_DMG=false

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=true ;;
    --dmg) MAKE_DMG=true ;;
    -h|--help)
      echo "Usage: $0 [--universal] [--dmg]"
      echo "Env:   VERSION=1.2.2 SIGN_IDENTITY='-' (or local Keychain cert name)"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

cd "$ROOT_DIR"

echo "==> Building $APP_NAME ($VERSION)..."
if $UNIVERSAL; then
  echo "  -> Compiling arm64-apple-macosx..."
  swift build -c release --triple arm64-apple-macosx
  echo "  -> Compiling x86_64-apple-macosx..."
  swift build -c release --triple x86_64-apple-macosx
  ARM_BIN="$(swift build -c release --triple arm64-apple-macosx --show-bin-path)/$APP_NAME"
  X86_BIN="$(swift build -c release --triple x86_64-apple-macosx --show-bin-path)/$APP_NAME"
  mkdir -p "$ROOT_DIR/.build/universal"
  BIN_PATH="$ROOT_DIR/.build/universal/$APP_NAME"
  lipo -create "$ARM_BIN" "$X86_BIN" -output "$BIN_PATH"
else
  swift build -c release
  BIN_PATH="$(swift build -c release --show-bin-path)/$APP_NAME"
fi

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

DIST_DIR="$ROOT_DIR/dist"
APP_DIR="$DIST_DIR/$APP_NAME.app"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

cp "$BIN_PATH" "$APP_DIR/Contents/MacOS/$APP_NAME"
chmod +x "$APP_DIR/Contents/MacOS/$APP_NAME"

sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD_NUM/g" \
  "$ROOT_DIR/Resources/Info.plist" > "$APP_DIR/Contents/Info.plist"

# Bundle lightweight verified hot-songs chorus seed (~19 KB)
if [[ -f "$ROOT_DIR/Sources/ChorusCore/Resources/hot_chorus_seed.json" ]]; then
  cp "$ROOT_DIR/Sources/ChorusCore/Resources/hot_chorus_seed.json" "$APP_DIR/Contents/Resources/hot_chorus_seed.json"
fi

# Generate AppIcon.icns
TMP_ICONSET="$(mktemp -d)/AppIcon.iconset"
swift "$ROOT_DIR/scripts/generate_icon.swift" "$TMP_ICONSET"
iconutil -c icns "$TMP_ICONSET" -o "$APP_DIR/Contents/Resources/AppIcon.icns"
rm -rf "$(dirname "$TMP_ICONSET")"

echo "==> Signing $APP_DIR with identity: $SIGN_IDENTITY"
codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_DIR"
codesign --verify --deep --strict "$APP_DIR"

echo "==> Built: $APP_DIR"
ls -lh "$APP_DIR/Contents/MacOS/$APP_NAME"
file "$APP_DIR/Contents/MacOS/$APP_NAME"

if $MAKE_DMG; then
  DMG_STAGE="$(mktemp -d)"
  DMG_PATH="$DIST_DIR/${APP_NAME}-${VERSION}.dmg"
  rm -f "$DMG_PATH"
  cp -R "$APP_DIR" "$DMG_STAGE/"
  ln -s /Applications "$DMG_STAGE/Applications"
  hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGE" -ov -format UDZO "$DMG_PATH"
  rm -rf "$DMG_STAGE"
  echo "==> Created DMG: $DMG_PATH"
fi
