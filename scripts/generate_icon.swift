#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output_dir.iconset>\n", stderr)
    exit(1)
}

let outDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

func renderIcon(size: Int) -> Data {
    let s = CGFloat(size)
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

    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = rect.width * 0.225
    let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)

    // Apple Music inspired vibrant pink-coral gradient
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.99, green: 0.24, blue: 0.44, alpha: 1.0),
        NSColor(calibratedRed: 0.96, green: 0.16, blue: 0.36, alpha: 1.0),
        NSColor(calibratedRed: 0.78, green: 0.14, blue: 0.56, alpha: 1.0)
    ])!
    gradient.draw(in: path, angle: -55)

    // Subtle inner highlight border
    NSColor.white.withAlphaComponent(0.20).setStroke()
    path.lineWidth = max(1.0, s * 0.012)
    path.stroke()

    // Draw crisp white equalizer/chorus waveform bars
    let barHeights: [CGFloat] = [0.22, 0.46, 0.68, 0.40, 0.54]
    let barCount = barHeights.count
    let totalW = rect.width * 0.58
    let barW = totalW / CGFloat(barCount * 2 - 1)
    let startX = rect.midX - totalW / 2.0

    for (idx, frac) in barHeights.enumerated() {
        let h = rect.height * frac * 0.72
        let x = startX + CGFloat(idx) * barW * 2.0
        let y = rect.midY - h / 2.0
        let barRect = NSRect(x: x, y: y, width: barW, height: h)
        let barPath = NSBezierPath(roundedRect: barRect, xRadius: barW / 2.0, yRadius: barW / 2.0)
        // Highlight center climax bar brighter
        let alpha: CGFloat = (idx == 2) ? 1.0 : 0.88
        NSColor.white.withAlphaComponent(alpha).setFill()
        barPath.fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for spec in specs {
    let data = renderIcon(size: spec.px)
    try data.write(to: outDir.appendingPathComponent(spec.name))
}
