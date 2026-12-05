#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP_BUNDLE="$ROOT/build/Beam.app"
INSTALL=false

if [[ "${1:-}" == "--install" ]]; then
  INSTALL=true
fi

echo "==> Building Rust core library (beam-core)..."
cargo build --release --offline --manifest-path "$ROOT/core/Cargo.toml"

echo "==> Building SwiftUI application (beam)..."
swift build -c release --package-path "$ROOT/app"
BIN_DIR="$(swift build -c release --package-path "$ROOT/app" --show-bin-path)"
BINARY_PATH="$BIN_DIR/beam"

if [[ ! -x "$BINARY_PATH" ]]; then
  echo "Error: Built binary not found at $BINARY_PATH" >&2
  exit 1
fi

echo "==> Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/beam"
chmod +x "$APP_BUNDLE/Contents/MacOS/beam"
cp "$ROOT/app/Resources/JetBrainsMono.ttf" "$APP_BUNDLE/Contents/Resources/JetBrainsMono.ttf"

echo "==> Compiling Asset Catalog (Assets.car + AppIcon.icns)..."
ICON_TMP="$(mktemp -d)"
trap 'rm -rf "$ICON_TMP"' EXIT
xcrun actool "$ROOT/app/Resources/Assets.xcassets" \
  --compile "$APP_BUNDLE/Contents/Resources" \
  --app-icon AppIcon \
  --minimum-deployment-target 14.0 \
  --platform macosx \
  --output-partial-info-plist "$ICON_TMP/assetcatalog.plist" >/dev/null

cat > "$APP_BUNDLE/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>ATSApplicationFontsPath</key>
  <string>JetBrainsMono.ttf</string>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>Beam</string>
  <key>CFBundleExecutable</key>
  <string>beam</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleIconName</key>
  <string>AppIcon</string>
  <key>CFBundleIdentifier</key>
  <string>com.emreokur.beam</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>Beam</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>2.0.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSApplicationCategoryType</key>
  <string>public.app-category.productivity</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSAppleEventsUsageDescription</key>
  <string>Beam uses Apple Events to run user AppleScripts and control apps like Spotify and Calendar.</string>
  <key>NSCalendarsFullAccessUsageDescription</key>
  <string>Beam displays your upcoming calendar events and meeting links.</string>
  <key>NSCalendarsUsageDescription</key>
  <string>Beam displays your upcoming calendar events and meeting links.</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSLocationWhenInUseUsageDescription</key>
  <string>Beam uses Location Services on macOS to read the active Wi-Fi network name (SSID).</string>
</dict>
</plist>
PLIST

echo "==> Ad-hoc code signing Beam.app..."
codesign --force --deep --sign - --entitlements "$ROOT/app/Resources/beam-macOS.entitlements" "$APP_BUNDLE"

if [[ "$INSTALL" == "true" ]]; then
  echo "==> Installing to /Applications/Beam.app..."
  pkill -x "Beam" || true
  pkill -x "beam" || true
  sleep 0.6
  rm -rf "/Applications/Beam.app"
  cp -R "$APP_BUNDLE" "/Applications/Beam.app"
  open "/Applications/Beam.app"
  echo "==> Installed and launched /Applications/Beam.app."
else
  echo "==> Build succeeded: $APP_BUNDLE"
fi
