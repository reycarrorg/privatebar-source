#!/usr/bin/env swift

import AppKit
import Foundation

let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let projectURL = scriptURL.deletingLastPathComponent().deletingLastPathComponent()
let outputURL = projectURL
    .appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true)

let fileManager = FileManager.default
try fileManager.createDirectory(at: outputURL, withIntermediateDirectories: true)

func renderIcon(size: Int) throws {
    guard let bitmap = NSBitmapImageRep(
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
    ) else {
        throw NSError(domain: "PrivateBarIcon", code: 1)
    }

    let context = NSGraphicsContext(bitmapImageRep: bitmap)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let s = CGFloat(size)
    let inset = s * 0.055
    let canvas = NSRect(x: 0, y: 0, width: s, height: s)
    NSColor.clear.setFill()
    canvas.fill()

    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowBlurRadius = s * 0.045
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.022)
    shadow.set()

    let backgroundRect = canvas.insetBy(dx: inset, dy: inset)
    let background = NSBezierPath(
        roundedRect: backgroundRect,
        xRadius: s * 0.22,
        yRadius: s * 0.22
    )
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.17, green: 0.15, blue: 0.45, alpha: 1),
        NSColor(calibratedRed: 0.11, green: 0.42, blue: 0.58, alpha: 1),
        NSColor(calibratedRed: 0.08, green: 0.68, blue: 0.62, alpha: 1)
    ])!
    gradient.draw(in: background, angle: -45)

    NSShadow().set()
    let barRect = NSRect(x: s * 0.16, y: s * 0.43, width: s * 0.68, height: s * 0.19)
    let bar = NSBezierPath(roundedRect: barRect, xRadius: s * 0.065, yRadius: s * 0.065)
    NSColor.white.withAlphaComponent(0.18).setFill()
    bar.fill()
    NSColor.white.withAlphaComponent(0.28).setStroke()
    bar.lineWidth = max(1, s * 0.005)
    bar.stroke()

    let dotRadius = s * 0.026
    for (index, alpha) in [0.24, 0.43, 0.68].enumerated() {
        let x = s * (0.235 + CGFloat(index) * 0.085)
        let dot = NSBezierPath(ovalIn: NSRect(x: x, y: s * 0.497, width: dotRadius * 2, height: dotRadius * 2))
        NSColor.white.withAlphaComponent(alpha).setFill()
        dot.fill()
    }

    NSColor.white.withAlphaComponent(0.88).setStroke()
    let separator = NSBezierPath()
    separator.move(to: NSPoint(x: s * 0.505, y: s * 0.465))
    separator.line(to: NSPoint(x: s * 0.505, y: s * 0.588))
    separator.lineWidth = s * 0.018
    separator.lineCapStyle = .round
    separator.stroke()

    let chevron = NSBezierPath()
    chevron.move(to: NSPoint(x: s * 0.56, y: s * 0.47))
    chevron.line(to: NSPoint(x: s * 0.615, y: s * 0.525))
    chevron.line(to: NSPoint(x: s * 0.56, y: s * 0.58))
    chevron.lineWidth = s * 0.025
    chevron.lineJoinStyle = .round
    chevron.lineCapStyle = .round
    chevron.stroke()

    let ringRect = NSRect(x: s * 0.675, y: s * 0.465, width: s * 0.12, height: s * 0.12)
    NSColor.white.withAlphaComponent(0.35).setStroke()
    let ringBackground = NSBezierPath(ovalIn: ringRect)
    ringBackground.lineWidth = s * 0.015
    ringBackground.stroke()

    NSColor.white.setStroke()
    let ring = NSBezierPath()
    ring.appendArc(
        withCenter: NSPoint(x: ringRect.midX, y: ringRect.midY),
        radius: ringRect.width / 2,
        startAngle: 90,
        endAngle: -160,
        clockwise: true
    )
    ring.lineWidth = s * 0.018
    ring.lineCapStyle = .round
    ring.stroke()

    let shield = NSBezierPath()
    shield.move(to: NSPoint(x: s * 0.50, y: s * 0.82))
    shield.curve(to: NSPoint(x: s * 0.36, y: s * 0.74), controlPoint1: NSPoint(x: s * 0.46, y: s * 0.80), controlPoint2: NSPoint(x: s * 0.40, y: s * 0.77))
    shield.curve(to: NSPoint(x: s * 0.50, y: s * 0.17), controlPoint1: NSPoint(x: s * 0.35, y: s * 0.47), controlPoint2: NSPoint(x: s * 0.39, y: s * 0.28))
    shield.curve(to: NSPoint(x: s * 0.64, y: s * 0.74), controlPoint1: NSPoint(x: s * 0.61, y: s * 0.28), controlPoint2: NSPoint(x: s * 0.65, y: s * 0.47))
    shield.curve(to: NSPoint(x: s * 0.50, y: s * 0.82), controlPoint1: NSPoint(x: s * 0.60, y: s * 0.77), controlPoint2: NSPoint(x: s * 0.54, y: s * 0.80))
    shield.close()
    NSColor.white.withAlphaComponent(0.14).setFill()
    shield.fill()
    NSColor.white.withAlphaComponent(0.22).setStroke()
    shield.lineWidth = s * 0.008
    shield.stroke()

    NSGraphicsContext.restoreGraphicsState()

    guard let png = bitmap.representation(using: .png, properties: [:]) else {
        throw NSError(domain: "PrivateBarIcon", code: 2)
    }
    try png.write(to: outputURL.appendingPathComponent("icon_\(size).png"), options: .atomic)
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    try renderIcon(size: size)
}

print("Generated PrivateBar icon set at \(outputURL.path)")
