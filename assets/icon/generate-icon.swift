import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate-icon.swift <iconset-dir> [source-png]\n", stderr)
    exit(1)
}

let iconsetPath = CommandLine.arguments[1]
let scriptURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
let defaultMasterURL = scriptURL.deletingLastPathComponent().appendingPathComponent("AppIcon-1024.png")
let masterURL = CommandLine.arguments.count >= 3
    ? URL(fileURLWithPath: CommandLine.arguments[2])
    : defaultMasterURL

guard let masterImage = NSImage(contentsOf: masterURL),
      let masterCG = masterImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    fputs("Failed to load master icon PNG at \(masterURL.path)\n", stderr)
    exit(1)
}

func resampleIcon(cgImage: CGImage, size: Int) -> Data {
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
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))
    cg.interpolationQuality = .high
    cg.draw(cgImage, in: CGRect(x: 0, y: 0, width: s, height: s))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let specs: [(Int, String)] = [
    (16, "icon_16x16.png"),
    (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"),
    (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"),
    (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"),
    (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"),
    (1024, "icon_512x512@2x.png")
]

let iconsetURL = URL(fileURLWithPath: iconsetPath, isDirectory: true)
for (sz, name) in specs {
    try resampleIcon(cgImage: masterCG, size: sz).write(to: iconsetURL.appendingPathComponent(name))
}
