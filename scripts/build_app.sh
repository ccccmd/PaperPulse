#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

ICON_TMP=""
cleanup() {
  if [[ -n "$ICON_TMP" && -d "$ICON_TMP" ]]; then
    rm -rf "$ICON_TMP"
  fi
}
trap cleanup EXIT

echo "==> [1/4] Building CCFGlass (Release)..."
swift build -c release --product CCFGlass
BIN_DIR="$(swift build -c release --show-bin-path)"

APP_DIR="$ROOT_DIR/dist/CCFGlass.app"
ZIP_PATH="$ROOT_DIR/dist/CCFGlass-macOS-arm64.zip"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

rm -rf "$APP_DIR" "$ZIP_PATH"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "==> [2/4] Generating custom frosted-emerald AppIcon.icns..."
ICON_TMP="$(mktemp -d)"
ICONSET_DIR="$ICON_TMP/AppIcon.iconset"
mkdir -p "$ICONSET_DIR"

cat > "$ICON_TMP/gen_icon.swift" <<'EOF'
import AppKit

let size = 1024
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: size,
    pixelsHigh: size,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let rect = NSRect(x: 84, y: 84, width: 856, height: 856)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 200, yRadius: 200)

// Deep smoked glass base gradient
let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.11, green: 0.13, blue: 0.15, alpha: 1.0),
    NSColor(calibratedRed: 0.05, green: 0.06, blue: 0.07, alpha: 1.0)
])!
bgGrad.draw(in: bgPath, angle: -55)

// Ambient emerald glow
let glowRect = NSRect(x: 200, y: 180, width: 624, height: 624)
let glowPath = NSBezierPath(ovalIn: glowRect)
let glowGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.35, green: 0.88, blue: 0.45, alpha: 0.26),
    NSColor(calibratedRed: 0.35, green: 0.88, blue: 0.45, alpha: 0.0)
])!
glowGrad.draw(in: glowPath, relativeCenterPosition: .zero)

// Specular border
NSColor(calibratedWhite: 1.0, alpha: 0.26).setStroke()
bgPath.lineWidth = 10
bgPath.stroke()

// Layered glass cards inside icon
let backCard = NSBezierPath(roundedRect: NSRect(x: 290, y: 310, width: 470, height: 430), xRadius: 72, yRadius: 72)
NSColor(calibratedWhite: 1.0, alpha: 0.08).setFill()
backCard.fill()
NSColor(calibratedWhite: 1.0, alpha: 0.22).setStroke()
backCard.lineWidth = 6
backCard.stroke()

let frontCard = NSBezierPath(roundedRect: NSRect(x: 240, y: 245, width: 470, height: 450), xRadius: 76, yRadius: 76)
let emeraldGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.49, green: 0.91, blue: 0.53, alpha: 0.95),
    NSColor(calibratedRed: 0.18, green: 0.63, blue: 0.26, alpha: 0.95)
])!
emeraldGrad.draw(in: frontCard, angle: -45)

// Crisp dark bars inside front emerald card
NSColor(calibratedRed: 0.04, green: 0.13, blue: 0.06, alpha: 0.88).setFill()
NSBezierPath(roundedRect: NSRect(x: 305, y: 555, width: 220, height: 42), xRadius: 21, yRadius: 21).fill()
NSBezierPath(roundedRect: NSRect(x: 305, y: 465, width: 330, height: 34), xRadius: 17, yRadius: 17).fill()
NSBezierPath(roundedRect: NSRect(x: 305, y: 385, width: 270, height: 34), xRadius: 17, yRadius: 17).fill()

NSGraphicsContext.restoreGraphicsState()

let pngData = rep.representation(using: .png, properties: [:])!
try! pngData.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
EOF

swift "$ICON_TMP/gen_icon.swift" "$ICON_TMP/base1024.png"

for sz in 16 32 128 256 512; do
  sips -z $sz $sz "$ICON_TMP/base1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}.png" >/dev/null
  sz2=$((sz * 2))
  sips -z $sz2 $sz2 "$ICON_TMP/base1024.png" --out "$ICONSET_DIR/icon_${sz}x${sz}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET_DIR" -o "$RES_DIR/AppIcon.icns"

echo "==> [3/4] Assembling dist/CCFGlass.app bundle..."
cp "$BIN_DIR/CCFGlass" "$MACOS_DIR/CCFGlass"
chmod +x "$MACOS_DIR/CCFGlass"

if [[ ! -d "$BIN_DIR/CCFGlass_CCFGlassCore.bundle" ]]; then
  echo "ERROR: Missing SwiftPM resource bundle at $BIN_DIR/CCFGlass_CCFGlassCore.bundle" >&2
  exit 1
fi
cp -R "$BIN_DIR/CCFGlass_CCFGlassCore.bundle" "$RES_DIR/CCFGlass_CCFGlassCore.bundle"

cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>CCFGlass</string>
    <key>CFBundleExecutable</key>
    <string>CCFGlass</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.ned.ccfglass</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>CCFGlass</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.1.0</string>
    <key>CFBundleVersion</key>
    <string>21</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCalendarsWriteOnlyAccessUsageDescription</key>
    <string>CCFGlass 需要日历写入权限，以便将您关注的 CCF 会议截稿日、录用放榜日或期刊返修截止时间一键添加至 macOS 日历并设置提醒。</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>CCFGlass 需要访问日历以同步您关注的 CCF 学术截稿与放榜提醒。</string>
</dict>
</plist>
EOF

echo "==> [4/4] Ad-hoc inside-out code signing & archiving CCFGlass.app..."
codesign --force --sign - "$MACOS_DIR/CCFGlass"
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "==> Build succeeded: $APP_DIR (Archive: $ZIP_PATH)"
du -sh "$APP_DIR" "$ZIP_PATH"
