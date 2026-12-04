// Draws the app icon: the loop ring with one chord lit, and the record disc in the middle.
// Usage: swift scripts/make-icon.swift Loop/Assets.xcassets/AppIcon.appiconset/icon-1024.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write("usage: swift scripts/make-icon.swift <out.png>\n".data(using: .utf8)!)
    exit(2)
}
let size = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!
// No alpha channel: App Store icons must be opaque.
let context = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!

// The accent colour of the app (Loop/Assets.xcassets/AccentColor.colorset).
let accent = CGColor(srgbRed: 1.0, green: 0.33, blue: 0.36, alpha: 1)
let faint = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 0.28)

context.setFillColor(CGColor(srgbRed: 0.05, green: 0.05, blue: 0.07, alpha: 1))
context.fill(CGRect(x: 0, y: 0, width: size, height: size))

let centre = CGPoint(x: size / 2, y: size / 2)
context.setLineWidth(72)
context.setLineCap(.butt)
// Four arcs with 6° gaps, from 12 o'clock clockwise; the first (top right) is lit. Core Graphics
// has y up, so clockwise on screen is a decreasing angle.
for quarter in 0..<4 {
    let start = 90.0 - Double(quarter) * 90 - 3
    let end = start - 84
    context.setStrokeColor(quarter == 0 ? accent : faint)
    context.addArc(
        center: centre, radius: 300, startAngle: start * .pi / 180, endAngle: end * .pi / 180, clockwise: true)
    context.strokePath()
}

context.setFillColor(accent)
context.fillEllipse(in: CGRect(x: centre.x - 120, y: centre.y - 120, width: 240, height: 240))

let url = URL(fileURLWithPath: CommandLine.arguments[1])
let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
CGImageDestinationAddImage(destination, context.makeImage()!, nil)
guard CGImageDestinationFinalize(destination) else { exit(1) }
