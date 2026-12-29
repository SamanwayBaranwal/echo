// Draws the app icon: swift Resources/icon.swift <out.iconset>
import AppKit
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try! FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
for pt in [16, 32, 128, 256, 512] { for scale in [1, 2] {
    let px = pt * scale, s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(red: 0.05, green: 0.42, blue: 0.39, alpha: 1).setFill()
    NSBezierPath(roundedRect: .init(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8), xRadius: s * 0.18, yRadius: s * 0.18).fill()
    NSColor.white.setFill()
    for (i, h) in [0.14, 0.30, 0.44, 0.24, 0.36, 0.16].enumerated() {
        let w = s * 0.055
        NSBezierPath(roundedRect: .init(x: s * (0.235 + 0.095 * CGFloat(i)), y: s * (0.5 - h / 2), width: w, height: s * h), xRadius: w / 2, yRadius: w / 2).fill()
    }
    try! rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent("icon_\(pt)x\(pt)\(scale == 2 ? "@2x" : "").png"))
}}
