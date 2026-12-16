#!/usr/bin/env python3
"""
Packs multi-resolution PNG frames (16, 32, 48, 64, 128, 256) into a standard Windows Vista/10/11 .ico file.
"""
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent.parent
OUT_ICO = ROOT / "windows" / "PaperPulse.Windows" / "Assets" / "AppIcon.ico"
OUT_ICO.parent.mkdir(parents=True, exist_ok=True)

SWIFT_GEN = """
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

let rect = NSRect(x: 64, y: 64, width: 896, height: 896)
let bgPath = NSBezierPath(roundedRect: rect, xRadius: 210, yRadius: 210)

let bgGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.10, green: 0.125, blue: 0.145, alpha: 1.0),
    NSColor(calibratedRed: 0.045, green: 0.055, blue: 0.068, alpha: 1.0)
])!
bgGrad.draw(in: bgPath, angle: -55)

let glowRect = NSRect(x: 160, y: 160, width: 704, height: 704)
let glowPath = NSBezierPath(ovalIn: glowRect)
let glowGrad = NSGradient(colors: [
    NSColor(calibratedRed: 0.36, green: 0.90, blue: 0.48, alpha: 0.30),
    NSColor(calibratedRed: 0.36, green: 0.90, blue: 0.48, alpha: 0.0)
])!
glowGrad.draw(in: glowPath, relativeCenterPosition: .zero)

NSColor(calibratedWhite: 1.0, alpha: 0.30).setStroke()
bgPath.lineWidth = 12
bgPath.stroke()

let paperCard = NSBezierPath(roundedRect: NSRect(x: 230, y: 198, width: 564, height: 628), xRadius: 88, yRadius: 88)
NSColor(calibratedWhite: 1.0, alpha: 0.08).setFill()
paperCard.fill()
NSColor(calibratedWhite: 1.0, alpha: 0.24).setStroke()
paperCard.lineWidth = 7
paperCard.stroke()

NSColor(calibratedWhite: 1.0, alpha: 0.17).setFill()
NSBezierPath(roundedRect: NSRect(x: 300, y: 706, width: 230, height: 30), xRadius: 15, yRadius: 15).fill()
NSColor(calibratedWhite: 1.0, alpha: 0.11).setFill()
NSBezierPath(roundedRect: NSRect(x: 300, y: 648, width: 400, height: 22), xRadius: 11, yRadius: 11).fill()

let pulse = NSBezierPath()
pulse.lineJoinStyle = .round
pulse.lineCapStyle = .round
pulse.move(to: NSPoint(x: 156, y: 446))
pulse.line(to: NSPoint(x: 332, y: 446))
pulse.line(to: NSPoint(x: 392, y: 526))
pulse.line(to: NSPoint(x: 454, y: 312))
pulse.line(to: NSPoint(x: 538, y: 636))
pulse.line(to: NSPoint(x: 614, y: 388))
pulse.line(to: NSPoint(x: 670, y: 446))
pulse.line(to: NSPoint(x: 864, y: 446))

NSColor(calibratedRed: 0.35, green: 0.90, blue: 0.46, alpha: 0.32).setStroke()
pulse.lineWidth = 52
pulse.stroke()

NSColor(calibratedRed: 0.50, green: 0.93, blue: 0.55, alpha: 0.98).setStroke()
pulse.lineWidth = 26
pulse.stroke()

let tipRect = NSRect(x: 838, y: 420, width: 52, height: 52)
NSColor(calibratedRed: 0.74, green: 0.99, blue: 0.77, alpha: 1.0).setFill()
NSBezierPath(ovalIn: tipRect).fill()

NSGraphicsContext.restoreGraphicsState()
let pngData = rep.representation(using: .png, properties: [:])!
try! pngData.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
"""

sizes = [16, 32, 48, 64, 128, 256]
with tempfile.TemporaryDirectory() as tmp:
    tmp_path = Path(tmp)
    swift_file = tmp_path / "gen.swift"
    base_png = tmp_path / "base1024.png"
    swift_file.write_text(SWIFT_GEN, encoding="utf-8")
    subprocess.check_call(["swift", str(swift_file), str(base_png)])

    png_blobs = []
    for sz in sizes:
        out_png = tmp_path / f"icon_{sz}.png"
        subprocess.check_call(["sips", "-z", str(sz), str(sz), str(base_png), "--out", str(out_png)], stdout=subprocess.DEVNULL)
        png_blobs.append((sz, out_png.read_bytes()))

    # Build standard ICO binary header + directory entries + PNG payloads
    header = struct.pack("<HHH", 0, 1, len(png_blobs))
    offset = 6 + 16 * len(png_blobs)
    entries = []
    payloads = []
    for sz, data in png_blobs:
        dim_byte = 0 if sz >= 256 else sz
        entry = struct.pack("<BBBBHHII", dim_byte, dim_byte, 0, 0, 1, 32, len(data), offset)
        entries.append(entry)
        payloads.append(data)
        offset += len(data)

    OUT_ICO.write_bytes(header + b"".join(entries) + b"".join(payloads))
    print(f"Generated multi-resolution Windows icon: {OUT_ICO} ({OUT_ICO.stat().st_size} bytes)")
