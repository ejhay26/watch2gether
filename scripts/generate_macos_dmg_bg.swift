#!/usr/bin/env swift
import Cocoa

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "dmg_bg.png"
let width = 600
let height = 380

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: width,
    pixelsHigh: height,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
) else {
    fputs("Failed to create bitmap\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else {
    fputs("Failed to create graphics context\n", stderr)
    exit(1)
}
NSGraphicsContext.current = ctx
let cg = ctx.cgContext

// Clean neutral macOS Finder background with subtle top-to-bottom tint
let topColor = NSColor(calibratedRed: 0.965, green: 0.960, blue: 0.978, alpha: 1.0)
let botColor = NSColor(calibratedRed: 0.918, green: 0.910, blue: 0.941, alpha: 1.0)
if let gradient = NSGradient(starting: topColor, ending: botColor) {
    gradient.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: -90)
}

// Header: "Install JakiFlix for Mac"
let title = NSMutableAttributedString()
let baseFont = NSFont.systemFont(ofSize: 25, weight: .regular)
let brandFont = NSFont.systemFont(ofSize: 25, weight: .bold)
let darkInk = NSColor(calibratedRed: 0.13, green: 0.10, blue: 0.16, alpha: 1.0)
let magenta = NSColor(calibratedRed: 0.369, green: 0.0, blue: 0.259, alpha: 1.0)

title.append(NSAttributedString(string: "Install ", attributes: [.font: baseFont, .foregroundColor: darkInk]))
title.append(NSAttributedString(string: "JakiFlix", attributes: [.font: brandFont, .foregroundColor: magenta]))
title.append(NSAttributedString(string: " for Mac", attributes: [.font: baseFont, .foregroundColor: darkInk]))

let titleSize = title.size()
title.draw(at: NSPoint(x: (CGFloat(width) - titleSize.width) / 2.0, y: CGFloat(height) - 72.0))

// Centered rounded arrow pointing from JakiFlix.app (x=165) to Applications (x=435)
// Finder icon Y=205 from top corresponds to CG Y = 380 - 205 = 175
let arrowCenterY: CGFloat = 185.0
let shaftStartX: CGFloat = 256.0
let shaftEndX: CGFloat = 324.0
let tipX: CGFloat = 348.0
let halfShaft: CGFloat = 9.0
let headHalfHeight: CGFloat = 23.0

let arrowPath = NSBezierPath()
arrowPath.move(to: NSPoint(x: shaftStartX + 4, y: arrowCenterY + halfShaft))
arrowPath.line(to: NSPoint(x: shaftEndX, y: arrowCenterY + halfShaft))
arrowPath.line(to: NSPoint(x: shaftEndX, y: arrowCenterY + headHalfHeight))
arrowPath.line(to: NSPoint(x: tipX, y: arrowCenterY))
arrowPath.line(to: NSPoint(x: shaftEndX, y: arrowCenterY - headHalfHeight))
arrowPath.line(to: NSPoint(x: shaftEndX, y: arrowCenterY - halfShaft))
arrowPath.line(to: NSPoint(x: shaftStartX + 4, y: arrowCenterY - halfShaft))
arrowPath.curve(
    to: NSPoint(x: shaftStartX + 4, y: arrowCenterY + halfShaft),
    controlPoint1: NSPoint(x: shaftStartX - 2, y: arrowCenterY - halfShaft),
    controlPoint2: NSPoint(x: shaftStartX - 2, y: arrowCenterY + halfShaft)
)
arrowPath.close()

NSColor(calibratedRed: 0.77, green: 0.74, blue: 0.81, alpha: 0.92).setFill()
arrowPath.fill()

// Bottom drag-and-drop instruction
let hint = NSAttributedString(
    string: "Drag and drop JakiFlix.app into Applications to install",
    attributes: [
        .font: NSFont.systemFont(ofSize: 12.5, weight: .medium),
        .foregroundColor: NSColor(calibratedRed: 0.42, green: 0.37, blue: 0.47, alpha: 1.0),
    ]
)
let hintSize = hint.size()
hint.draw(at: NSPoint(x: (CGFloat(width) - hintSize.width) / 2.0, y: 34.0))

cg.flush()
NSGraphicsContext.restoreGraphicsState()

guard let pngData = rep.representation(using: .png, properties: [:]) else {
    fputs("Failed to encode PNG\n", stderr)
    exit(1)
}
try pngData.write(to: URL(fileURLWithPath: outPath))
print("Generated macOS DMG background at \(outPath)")
