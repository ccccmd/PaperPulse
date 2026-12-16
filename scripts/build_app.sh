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

echo "==> [1/4] Building PaperPulse (Release)..."
swift build -c release --product PaperPulse
BIN_DIR="$(swift build -c release --show-bin-path)"

APP_DIR="$ROOT_DIR/dist/PaperPulse.app"
ZIP_PATH="$ROOT_DIR/dist/PaperPulse-macOS-arm64.zip"
CONTENTS_DIR="$APP_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RES_DIR="$CONTENTS_DIR/Resources"

# Clean previous build outputs (including any legacy CCFGlass artifacts)
rm -rf "$APP_DIR" "$ZIP_PATH" "$ROOT_DIR/dist/CCFGlass.app" "$ROOT_DIR/dist/CCFGlass-macOS-arm64.zip"
mkdir -p "$MACOS_DIR" "$RES_DIR"

echo "==> [2/4] Generating custom frosted-emerald PaperPulse AppIcon.icns..."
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
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 204, yRadius: 204)

// Deep smoked obsidian glass base gradient
let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.10, green: 0.125, blue: 0.145, alpha: 1.0),
    NSColor(calibratedRed: 0.045, green: 0.055, blue: 0.068, alpha: 1.0)
])!
bgGrad.draw(in: bgPath, angle: -55)

// Ambient emerald optical pulse aura
let glowRect = NSRect(x: 180, y: 170, width: 664, height: 664)
let glowPath = NSBezierPath(ovalIn: glowRect)
let glowGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.36, green: 0.90, blue: 0.48, alpha: 0.28),
    NSColor(calibratedRed: 0.36, green: 0.90, blue: 0.48, alpha: 0.0)
])!
glowGrad.draw(in: glowPath, relativeCenterPosition: .zero)

// Specular outer glass rim
NSColor(calibratedWhite: 1.0, alpha: 0.28).setStroke()
bgPath.lineWidth = 10
bgPath.stroke()

// Translucent frosted manuscript page card in background
let paperCard = NSBezierPath(roundedRect: NSRect(x: 242, y: 214, width: 540, height: 596), xRadius: 84, yRadius: 84)
NSColor(calibratedWhite: 1.0, alpha: 0.075).setFill()
paperCard.fill()
NSColor(calibratedWhite: 1.0, alpha: 0.22).setStroke()
paperCard.lineWidth = 6
paperCard.stroke()

// Subtle manuscript header lines at top of glass card
NSColor(calibratedWhite: 1.0, alpha: 0.16).setFill()
NSBezierPath(roundedRect: NSRect(x: 310, y: 690, width: 220, height: 28), xRadius: 14, yRadius: 14).fill()
NSColor(calibratedWhite: 1.0, alpha: 0.10).setFill()
NSBezierPath(roundedRect: NSRect(x: 310, y: 636, width: 380, height: 20), xRadius: 10, yRadius: 10).fill()

// Glowing Emerald ECG Pulse Waveform ("PaperPulse" signature)
let pulse = NSBezierPath()
pulse.lineJoinStyle = .round
pulse.lineCapStyle = .round
pulse.move(to: NSPoint(x: 176, y: 446))
pulse.line(to: NSPoint(x: 338, y: 446))
pulse.line(to: NSPoint(x: 394, y: 522))
pulse.line(to: NSPoint(x: 454, y: 318))
pulse.line(to: NSPoint(x: 536, y: 626))
pulse.line(to: NSPoint(x: 610, y: 392))
pulse.line(to: NSPoint(x: 664, y: 446))
pulse.line(to: NSPoint(x: 848, y: 446))

// Soft outer neon bloom around pulse line
NSColor(calibratedRed: 0.35, green: 0.90, blue: 0.46, alpha: 0.30).setStroke()
pulse.lineWidth = 48
pulse.stroke()

// Core crisp emerald-to-mint pulse stroke
NSColor(calibratedRed: 0.50, green: 0.93, blue: 0.55, alpha: 0.98).setStroke()
pulse.lineWidth = 24
pulse.stroke()

// Glowing live beacon dot at pulse tip
let tipRect = NSRect(x: 824, y: 422, width: 48, height: 48)
NSColor(calibratedRed: 0.72, green: 0.98, blue: 0.75, alpha: 1.0).setFill()
NSBezierPath(ovalIn: tipRect).fill()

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

echo "==> [3/4] Assembling dist/PaperPulse.app bundle..."
cp "$BIN_DIR/PaperPulse" "$MACOS_DIR/PaperPulse"
chmod +x "$MACOS_DIR/PaperPulse"

if [[ ! -d "$BIN_DIR/PaperPulse_PaperPulseCore.bundle" ]]; then
  echo "ERROR: Missing SwiftPM resource bundle at $BIN_DIR/PaperPulse_PaperPulseCore.bundle" >&2
  exit 1
fi
cp -R "$BIN_DIR/PaperPulse_PaperPulseCore.bundle" "$RES_DIR/PaperPulse_PaperPulseCore.bundle"

cat > "$CONTENTS_DIR/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>zh_CN</string>
    <key>CFBundleDisplayName</key>
    <string>PaperPulse</string>
    <key>CFBundleExecutable</key>
    <string>PaperPulse</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.ned.paperpulse</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>PaperPulse</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>2.2.0</string>
    <key>CFBundleVersion</key>
    <string>22</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSCalendarsWriteOnlyAccessUsageDescription</key>
    <string>PaperPulse 需要日历写入权限，以便将您关注的 CCF 会议截稿日、录用放榜日或期刊返修截止时间一键添加至 macOS 日历并设置提醒。</string>
    <key>NSCalendarsFullAccessUsageDescription</key>
    <string>PaperPulse 需要访问日历以同步您关注的 CCF 学术截稿与放榜提醒。</string>
</dict>
</plist>
EOF

echo "==> [4/4] Ad-hoc inside-out code signing & archiving PaperPulse.app..."
codesign --force --sign - "$MACOS_DIR/PaperPulse"
codesign --force --sign - "$APP_DIR"
codesign --verify --deep --strict --verbose=2 "$APP_DIR"

ditto -c -k --sequesterRsrc --keepParent "$APP_DIR" "$ZIP_PATH"

echo "==> Build succeeded: $APP_DIR (Archive: $ZIP_PATH)"
du -sh "$APP_DIR" "$ZIP_PATH"
