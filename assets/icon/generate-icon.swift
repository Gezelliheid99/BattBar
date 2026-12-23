import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate-icon.swift <iconset-dir>\n", stderr)
    exit(1)
}

let iconsetPath = CommandLine.arguments[1]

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
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    cg.clear(CGRect(x: 0, y: 0, width: s, height: s))

    // macOS squircle background
    let pad = s * 0.09
    let bgRect = CGRect(x: pad, y: pad, width: s - pad * 2, height: s - pad * 2)
    let radius = bgRect.width * 0.225
    let squircle = CGPath(roundedRect: bgRect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    cg.saveGState()
    cg.addPath(squircle)
    cg.clip()

    let colors = [
        CGColor(red: 0.11, green: 0.15, blue: 0.24, alpha: 1.0),
        CGColor(red: 0.06, green: 0.34, blue: 0.22, alpha: 1.0)
    ] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(grad, start: CGPoint(x: 0, y: s), end: CGPoint(x: s, y: 0), options: [])
    cg.restoreGState()

    // Subtle rim
    cg.addPath(squircle)
    cg.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    cg.setLineWidth(max(1, s * 0.014))
    cg.strokePath()

    // Battery body outline
    let bodyW = s * 0.50
    let bodyH = s * 0.28
    let bodyX = (s - bodyW) * 0.5 - s * 0.018
    let bodyY = (s - bodyH) * 0.5
    let bodyRect = CGRect(x: bodyX, y: bodyY, width: bodyW, height: bodyH)
    let bodyPath = CGPath(roundedRect: bodyRect, cornerWidth: s * 0.055, cornerHeight: s * 0.055, transform: nil)
    cg.addPath(bodyPath)
    cg.setStrokeColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.95))
    cg.setLineWidth(max(1.5, s * 0.036))
    cg.strokePath()

    // Battery cap
    let capW = s * 0.042
    let capH = s * 0.12
    let capRect = CGRect(x: bodyRect.maxX + s * 0.025, y: (s - capH) * 0.5, width: capW, height: capH)
    let capPath = CGPath(roundedRect: capRect, cornerWidth: capW * 0.45, cornerHeight: capW * 0.45, transform: nil)
    cg.addPath(capPath)
    cg.setFillColor(CGColor(red: 0.96, green: 0.98, blue: 1.0, alpha: 0.92))
    cg.fillPath()

    // 3 green charge bars inside battery
    let inset = s * 0.052
    let innerRect = bodyRect.insetBy(dx: inset, dy: inset)
    let gap = s * 0.022
    let barW = (innerRect.width - gap * 2) / 3.0
    let fillColors: [CGColor] = [
        CGColor(red: 0.22, green: 0.88, blue: 0.42, alpha: 1.0),
        CGColor(red: 0.20, green: 0.85, blue: 0.48, alpha: 1.0),
        CGColor(red: 0.18, green: 0.82, blue: 0.58, alpha: 1.0)
    ]
    for i in 0..<3 {
        let bx = innerRect.minX + CGFloat(i) * (barW + gap)
        let barRect = CGRect(x: bx, y: innerRect.minY, width: barW, height: innerRect.height)
        let barPath = CGPath(roundedRect: barRect, cornerWidth: s * 0.022, cornerHeight: s * 0.022, transform: nil)
        cg.addPath(barPath)
        cg.setFillColor(fillColors[i])
        cg.fillPath()
    }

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

for (sz, name) in specs {
    let url = URL(fileURLWithPath: iconsetPath).appendingPathComponent(name)
    try renderIcon(size: sz).write(to: url)
}
