import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = context

    let s = CGFloat(pixelSize)
    let inset = s * 0.08
    let cardRect = NSRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let radius = cardRect.width * 0.225

    // Background dark studio squircle with subtle teal glow gradient
    let bgPath = NSBezierPath(roundedRect: cardRect, xRadius: radius, yRadius: radius)
    if let gradient = NSGradient(colors: [
        NSColor(srgbRed: 0.05, green: 0.14, blue: 0.17, alpha: 1.0),
        NSColor(srgbRed: 0.06, green: 0.08, blue: 0.11, alpha: 1.0)
    ]) {
        gradient.draw(in: bgPath, angle: -55)
    }

    // Subtle rim highlight
    NSColor(srgbRed: 0.20, green: 0.85, blue: 0.76, alpha: 0.35).setStroke()
    bgPath.lineWidth = max(1, s * 0.015)
    bgPath.stroke()

    // Reading eye-line highlight band
    let bandY = s * 0.45
    let bandH = s * 0.18
    let bandRect = NSRect(x: cardRect.minX + s * 0.08, y: bandY, width: cardRect.width - s * 0.16, height: bandH)
    let bandPath = NSBezierPath(roundedRect: bandRect, xRadius: s * 0.045, yRadius: s * 0.045)
    NSColor(srgbRed: 0.10, green: 0.72, blue: 0.65, alpha: 0.26).setFill()
    bandPath.fill()

    // Left eye-line pointer triangle
    let tri = NSBezierPath()
    let triX = bandRect.minX + s * 0.04
    let triMidY = bandRect.midY
    let triW = s * 0.075
    let triH = s * 0.06
    tri.move(to: NSPoint(x: triX, y: triMidY - triH))
    tri.line(to: NSPoint(x: triX + triW, y: triMidY))
    tri.line(to: NSPoint(x: triX, y: triMidY + triH))
    tri.close()
    NSColor(srgbRed: 0.22, green: 0.90, blue: 0.80, alpha: 1.0).setFill()
    tri.fill()

    // Active bright line inside eye-line band
    let lineH = s * 0.055
    let activeLine = NSRect(x: triX + triW + s * 0.045, y: triMidY - lineH / 2, width: s * 0.44, height: lineH)
    NSColor.white.setFill()
    NSBezierPath(roundedRect: activeLine, xRadius: lineH / 2, yRadius: lineH / 2).fill()

    // Past (dimmed upper) text line
    let upperLine = NSRect(x: cardRect.minX + s * 0.16, y: bandRect.maxY + s * 0.075, width: s * 0.50, height: s * 0.046)
    NSColor.white.withAlphaComponent(0.32).setFill()
    NSBezierPath(roundedRect: upperLine, xRadius: upperLine.height / 2, yRadius: upperLine.height / 2).fill()

    // Upcoming (lower) text lines
    let lowerLine1 = NSRect(x: cardRect.minX + s * 0.16, y: bandRect.minY - s * 0.115, width: s * 0.52, height: s * 0.048)
    NSColor.white.withAlphaComponent(0.60).setFill()
    NSBezierPath(roundedRect: lowerLine1, xRadius: lowerLine1.height / 2, yRadius: lowerLine1.height / 2).fill()

    let lowerLine2 = NSRect(x: cardRect.minX + s * 0.16, y: lowerLine1.minY - s * 0.09, width: s * 0.34, height: s * 0.046)
    NSColor.white.withAlphaComponent(0.34).setFill()
    NSBezierPath(roundedRect: lowerLine2, xRadius: lowerLine2.height / 2, yRadius: lowerLine2.height / 2).fill()

    // Top tiny camera lens indicator dot
    let camD = s * 0.052
    let camRect = NSRect(x: (s - camD) / 2, y: cardRect.maxY - s * 0.095, width: camD, height: camD)
    NSColor(srgbRed: 0.22, green: 0.90, blue: 0.80, alpha: 0.88).setFill()
    NSBezierPath(ovalIn: camRect).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (filename, size) in specs {
    guard let data = renderIcon(pixelSize: size) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}
