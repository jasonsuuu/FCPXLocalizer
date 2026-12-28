#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/build"
DIST="$ROOT/dist"
APP="$DIST/FCPX 汉化.app"
EXECUTABLE="FCPXLocalizer"

cd "$ROOT"
echo "▶ 编译 Universal Release（Apple Silicon + Intel）"
swift build -c release --arch arm64 --arch x86_64
BINARY="$ROOT/.build/apple/Products/Release/$EXECUTABLE"
if [[ ! -f "$BINARY" ]]; then
  echo "未找到通用二进制：$BINARY" >&2
  exit 1
fi

rm -rf "$BUILD" "$APP"
mkdir -p "$BUILD" "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/$EXECUTABLE"
chmod +x "$APP/Contents/MacOS/$EXECUTABLE"

echo "▶ 生成应用图标"
ICON_PNG="$BUILD/AppIcon.png"
swift "$ROOT/Scripts/make_icon.swift" "$ICON_PNG"
ICONSET="$BUILD/AppIcon.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
  double=$((size * 2))
  sips -z "$size" "$size" "$ICON_PNG" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
  sips -z "$double" "$double" "$ICON_PNG" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>FCPX 汉化</string>
    <key>CFBundleDisplayName</key><string>FCPX 汉化</string>
    <key>CFBundleExecutable</key><string>FCPXLocalizer</string>
    <key>CFBundleIdentifier</key><string>com.fcpx.localizer</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>12.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSMoviesFolderUsageDescription</key><string>用于读取并汉化 Final Cut Pro 与 Motion 模板。</string>
    <key>NSAppTransportSecurity</key>
    <dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict>
</plist>
PLIST
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "▶ 签名与校验"
codesign --force --deep --options runtime \
  --entitlements "$ROOT/Resources/FCPXLocalizer.entitlements" \
  --sign - "$APP"
codesign --verify --verbose=1 "$APP"
echo "  架构: $(lipo -archs "$APP/Contents/MacOS/$EXECUTABLE")"
plutil -lint "$APP/Contents/Info.plist"

if [[ "${1:-}" == "--install" ]]; then
  mkdir -p "$HOME/Applications"
  rm -rf "$HOME/Applications/FCPX 汉化.app"
  cp -R "$APP" "$HOME/Applications/"
  echo "✅ 已安装到 $HOME/Applications/FCPX 汉化.app"
else
  echo "✅ 已生成 $APP"
fi
