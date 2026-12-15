#!/usr/bin/env swift
import Foundation
import AppKit
import CoreGraphics

let args = CommandLine.arguments
let outPNG = args.count > 1 ? args[1] : "icon_1024.png"

let size = 1024
let colorSpace = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(
    data: nil,
    width: size,
    height: size,
    bitsPerComponent: 8,
    bytesPerRow: 0,
    space: colorSpace,
    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
) else {
    fatalError("Failed to create CGContext")
}

let rect = CGRect(x: 0, y: 0, width: size, height: size)
ctx.setAllowsAntialiasing(true)
ctx.setShouldAntialias(true)

// Outer macOS squircle
let insetRect = rect.insetBy(dx: 72, dy: 72)
let bgPath = CGPath(roundedRect: insetRect, cornerWidth: 196, cornerHeight: 196, transform: nil)

ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()

let bgColors = [
    CGColor(red: 0.11, green: 0.15, blue: 0.25, alpha: 1.0),
    CGColor(red: 0.05, green: 0.07, blue: 0.14, alpha: 1.0)
] as CFArray
if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
    ctx.drawLinearGradient(
        grad,
        start: CGPoint(x: 0, y: CGFloat(size)),
        end: CGPoint(x: CGFloat(size), y: 0),
        options: []
    )
}

// Soft ambient sky/indigo glow
let glowCenter = CGPoint(x: 512, y: 580)
let glowColors = [
    CGColor(red: 0.24, green: 0.68, blue: 0.98, alpha: 0.34),
    CGColor(red: 0.42, green: 0.46, blue: 0.96, alpha: 0.14),
    CGColor(red: 0.05, green: 0.07, blue: 0.14, alpha: 0.0)
] as CFArray
if let glow = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 0.55, 1.0]) {
    ctx.drawRadialGradient(glow, startCenter: glowCenter, startRadius: 0, endCenter: glowCenter, endRadius: 440, options: [.drawsBeforeStartLocation])
}
ctx.restoreGState()

// Outer hairline rim
ctx.saveGState()
ctx.addPath(bgPath)
ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
ctx.setLineWidth(6)
ctx.strokePath()
ctx.restoreGState()

// Helper to draw frosted glass dock pill
func drawDockPill(rect: CGRect, cornerRadius: CGFloat, fillAlpha: CGFloat, strokeAlpha: CGFloat) {
    let path = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: fillAlpha))
    ctx.fillPath()
    ctx.addPath(path)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: strokeAlpha))
    ctx.setLineWidth(4.5)
    ctx.strokePath()
    ctx.restoreGState()
}

// Lower dock bar (representing the native macOS Dock)
let lowerRect = CGRect(x: 204, y: 214, width: 616, height: 156)
drawDockPill(rect: lowerRect, cornerRadius: 48, fillAlpha: 0.08, strokeAlpha: 0.18)

// Subtle muted tiles inside lower dock
let lowerTileW: CGFloat = 92
let lowerGap: CGFloat = 34
let lowerStartX = 512 - (lowerTileW * 4 + lowerGap * 3) / 2
for i in 0..<4 {
    let tx = lowerStartX + CGFloat(i) * (lowerTileW + lowerGap)
    let tileRect = CGRect(x: tx, y: 246, width: lowerTileW, height: lowerTileW)
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: 24, cornerHeight: 24, transform: nil)
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.fillPath()
    ctx.restoreGState()
}

// Upper elevated DockDock drawer pill
let upperRect = CGRect(x: 158, y: 432, width: 708, height: 216)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 36, color: CGColor(red: 0, green: 0, blue: 0, alpha: 0.45))
drawDockPill(rect: upperRect, cornerRadius: 62, fillAlpha: 0.18, strokeAlpha: 0.36)
ctx.restoreGState()

// Crisp colorful rounded app/folder tiles inside upper DockDock drawer
let tileColors: [(CGColor, CGColor)] = [
    (CGColor(red: 0.24, green: 0.84, blue: 0.96, alpha: 1.0), CGColor(red: 0.12, green: 0.56, blue: 0.96, alpha: 1.0)),
    (CGColor(red: 0.45, green: 0.52, blue: 0.99, alpha: 1.0), CGColor(red: 0.34, green: 0.32, blue: 0.92, alpha: 1.0)),
    (CGColor(red: 0.26, green: 0.88, blue: 0.68, alpha: 1.0), CGColor(red: 0.12, green: 0.68, blue: 0.56, alpha: 1.0)),
    (CGColor(red: 0.98, green: 0.68, blue: 0.28, alpha: 1.0), CGColor(red: 0.94, green: 0.44, blue: 0.24, alpha: 1.0))
]

let upperTileW: CGFloat = 128
let upperGap: CGFloat = 34
let upperStartX = 512 - (upperTileW * 4 + upperGap * 3) / 2
for (i, pair) in tileColors.enumerated() {
    let tx = upperStartX + CGFloat(i) * (upperTileW + upperGap)
    let tileRect = CGRect(x: tx, y: 476, width: upperTileW, height: upperTileW)
    let tilePath = CGPath(roundedRect: tileRect, cornerWidth: 32, cornerHeight: 32, transform: nil)
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.clip()
    if let g = CGGradient(colorsSpace: colorSpace, colors: [pair.0, pair.1] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(
            g,
            start: CGPoint(x: tileRect.minX, y: tileRect.maxY),
            end: CGPoint(x: tileRect.maxX, y: tileRect.minY),
            options: []
        )
    }
    ctx.restoreGState()

    // Subtle top gloss on each tile
    ctx.saveGState()
    ctx.addPath(tilePath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.28))
    ctx.setLineWidth(3)
    ctx.strokePath()
    ctx.restoreGState()
}

// Drawer pagination pill above upper dock (3 dots indicating multi-drawer)
let dotsPillRect = CGRect(x: 416, y: 706, width: 192, height: 52)
drawDockPill(rect: dotsPillRect, cornerRadius: 26, fillAlpha: 0.14, strokeAlpha: 0.26)

let dotXs: [CGFloat] = [466, 512, 558]
for (idx, dx) in dotXs.enumerated() {
    let r: CGFloat = idx == 1 ? 11 : 8
    let dotRect = CGRect(x: dx - r, y: 732 - r, width: r * 2, height: r * 2)
    ctx.saveGState()
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: idx == 1 ? 0.95 : 0.40))
    ctx.fillEllipse(in: dotRect)
    ctx.restoreGState()
}

guard let cgImage = ctx.makeImage() else {
    fatalError("Failed to make CGImage")
}
let rep = NSBitmapImageRep(cgImage: cgImage)
guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fatalError("Failed to encode PNG")
}
try pngData.write(to: URL(fileURLWithPath: outPNG))
print("Generated icon at \(outPNG)")
