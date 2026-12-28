//
//  make_icon.swift
//  Draws Deskterm's icon — a violet prompt on a black tile — and writes the
//  .iconset that `iconutil` turns into AppIcon.icns.
//
//  Usage: swift scripts/make_icon.swift design/AppIcon.iconset
//

import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "design/AppIcon.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
        green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255,
        alpha: alpha
    )
}

/// The icon on a 1024-pt canvas (y grows upwards), at `pixels` resolution.
func render(pixels: Int) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    )!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let context = NSGraphicsContext.current!.cgContext
    let scale = CGFloat(pixels) / 1024
    context.scaleBy(x: scale, y: scale)

    // The tile: macOS's icon grid — 824 pt square, continuous-looking corners.
    let tile = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
        cornerWidth: 186, cornerHeight: 186, transform: nil
    )
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: color(0x000000, 0.38))
    context.addPath(tile)
    context.setFillColor(color(0x08060E))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(tile)
    context.clip()
    let gradient = CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: [color(0x241A40), color(0x08060E)] as CFArray,
        locations: [0, 1]
    )!
    context.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    context.restoreGState()

    // A hairline of light on the edge, like the widget's own border.
    context.addPath(tile)
    context.setStrokeColor(color(0xFFFFFF, 0.10))
    context.setLineWidth(6)
    context.strokePath()

    // The prompt: a violet chevron…
    context.setStrokeColor(color(0xA78BFA))
    context.setLineWidth(86)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: 318, y: 672))
    context.addLine(to: CGPoint(x: 486, y: 512))
    context.addLine(to: CGPoint(x: 318, y: 352))
    context.strokePath()

    // …and the cursor waiting next to it.
    context.addPath(CGPath(
        roundedRect: CGRect(x: 556, y: 310, width: 200, height: 84),
        cornerWidth: 24, cornerHeight: 24, transform: nil
    ))
    context.setFillColor(color(0xEDE6FF))
    context.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024)
]
for variant in variants {
    try render(pixels: variant.pixels).write(to: output.appendingPathComponent("\(variant.name).png"))
}
print("✅  \(output.path)")
