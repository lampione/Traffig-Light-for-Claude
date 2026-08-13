import Cocoa

// Draws the DMG window background (600x400): a soft gradient, a traffic-light
// glyph on the left, an arrow, and the Applications target on the right.
// Usage: swift make-dmg-bg.swift <output.png>

let W = 600, H = 400
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H,
                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                          isPlanar: false, colorSpaceName: .deviceRGB,
                          bytesPerRow: 0, bitsPerPixel: 0)!
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = ctx
let c = ctx.cgContext

// background gradient
let cs = CGColorSpaceCreateDeviceRGB()
let grad = CGGradient(colorsSpace: cs, colors: [
    CGColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1),
    CGColor(red: 0.90, green: 0.92, blue: 0.95, alpha: 1),
] as CFArray, locations: [0, 1])!
c.drawLinearGradient(grad, start: CGPoint(x: 0, y: CGFloat(H)), end: CGPoint(x: 0, y: 0), options: [])

// arrow from the app spot toward the Applications spot (y is bottom-up)
let midY: CGFloat = 400 - 210   // matches the icon row used in make-dmg.sh
c.setStrokeColor(CGColor(red: 0.45, green: 0.5, blue: 0.55, alpha: 0.9))
c.setLineWidth(8)
c.setLineCap(.round)
c.move(to: CGPoint(x: 250, y: midY))
c.addLine(to: CGPoint(x: 350, y: midY))
c.strokePath()
c.beginPath()
c.move(to: CGPoint(x: 372, y: midY))
c.addLine(to: CGPoint(x: 344, y: midY + 16))
c.addLine(to: CGPoint(x: 344, y: midY - 16))
c.closePath()
c.setFillColor(CGColor(red: 0.45, green: 0.5, blue: 0.55, alpha: 0.9))
c.fillPath()

// caption
let para = NSMutableParagraphStyle(); para.alignment = .center
let text = "Drag Traffic Light into Applications"
let attrs: [NSAttributedString.Key: Any] = [
    .font: NSFont.systemFont(ofSize: 15, weight: .medium),
    .foregroundColor: NSColor(calibratedRed: 0.3, green: 0.34, blue: 0.4, alpha: 1),
    .paragraphStyle: para,
]
NSString(string: text).draw(in: NSRect(x: 0, y: 40, width: CGFloat(W), height: 24), withAttributes: attrs)

NSGraphicsContext.restoreGraphicsState()

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "bg.png"
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
