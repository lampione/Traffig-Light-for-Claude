import Cocoa

// Renders a traffic-light app icon as a .iconset folder of PNGs.
// Usage: swift make-icon.swift <output.iconset-dir>

func draw(in c: CGContext, px: CGFloat) {
    let u = px / 1024.0  // design in a 1024 grid
    func r(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> CGRect {
        CGRect(x: x * u, y: y * u, width: w * u, height: h * u)
    }
    // transparent background
    c.clear(CGRect(x: 0, y: 0, width: px, height: px))

    // body: dark rounded rectangle
    let body = r(312, 96, 400, 832)
    let path = CGPath(roundedRect: body, cornerWidth: 130 * u, cornerHeight: 130 * u, transform: nil)
    c.addPath(path)
    c.setFillColor(CGColor(red: 0.13, green: 0.14, blue: 0.16, alpha: 1))
    c.fillPath()

    // three lights (y is bottom-up in CG): green bottom, yellow mid, red top
    let lights: [(CGFloat, (CGFloat, CGFloat, CGFloat))] = [
        (760, (0.93, 0.26, 0.24)),  // red    (top)
        (512, (0.96, 0.80, 0.25)),  // yellow (middle)
        (264, (0.30, 0.80, 0.40)),  // green  (bottom)
    ]
    let radius: CGFloat = 118
    for (cy, rgb) in lights {
        let rect = r(512 - radius, cy - radius, radius * 2, radius * 2)
        c.setFillColor(CGColor(red: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1))
        c.fillEllipse(in: rect)
        // subtle highlight
        c.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
        c.fillEllipse(in: r(512 - radius * 0.55, cy + radius * 0.05, radius * 0.7, radius * 0.7))
    }
}

func png(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                              bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                              isPlanar: false, colorSpaceName: .deviceRGB,
                              bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = ctx
    draw(in: ctx.cgContext, px: CGFloat(px))
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset"
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

// (base point size, filename) — iconutil expects these exact names
let specs: [(Int, String)] = [
    (16, "icon_16x16.png"), (32, "icon_16x16@2x.png"),
    (32, "icon_32x32.png"), (64, "icon_32x32@2x.png"),
    (128, "icon_128x128.png"), (256, "icon_128x128@2x.png"),
    (256, "icon_256x256.png"), (512, "icon_256x256@2x.png"),
    (512, "icon_512x512.png"), (1024, "icon_512x512@2x.png"),
]
for (px, name) in specs {
    try! png(px).write(to: URL(fileURLWithPath: "\(out)/\(name)"))
}
print("wrote \(specs.count) PNGs to \(out)")
