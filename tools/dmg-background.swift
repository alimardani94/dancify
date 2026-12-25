// Draws the picture behind the icons in the installer window. Usage: swift dmg-background.swift <folder>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1]), size = NSSize(width: 640, height: 400)

func draw() {
    NSGradient(colors: [NSColor(srgbRed: 1.00, green: 0.72, blue: 0.42, alpha: 1), NSColor(srgbRed: 0.98, green: 0.50, blue: 0.50, alpha: 1)])!
        .draw(in: NSRect(origin: .zero, size: size), angle: -60)
    let centred = NSMutableParagraphStyle()
    centred.alignment = .center
    func write(_ text: String, _ font: NSFont, y: CGFloat) {
        text.draw(in: NSRect(x: 0, y: y, width: size.width, height: 40), withAttributes: [.font: font, .foregroundColor: NSColor(srgbRed: 0.24, green: 0.08, blue: 0.20, alpha: 1), .paragraphStyle: centred])
    }
    write("Drag Dancify to Applications", .systemFont(ofSize: 24, weight: .bold), y: 318)
    // An arrow from one icon to the other, with a hop in it.
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 262, y: 196))
    arrow.curve(to: NSPoint(x: 374, y: 196), controlPoint1: NSPoint(x: 296, y: 238), controlPoint2: NSPoint(x: 340, y: 238))
    arrow.move(to: NSPoint(x: 372, y: 223))
    arrow.line(to: NSPoint(x: 376, y: 194))
    arrow.line(to: NSPoint(x: 347, y: 197))
    arrow.lineWidth = 9
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    NSColor.white.setStroke()
    arrow.stroke()
}

for scale in [1, 2] {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale, bitsPerSample: 8, samplesPerPixel: 4,
                                  hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    draw()
    NSGraphicsContext.current!.flushGraphics()
    try! bitmap.representation(using: .png, properties: [:])!.write(to: folder.appending(path: scale == 1 ? "background.png" : "background@2x.png"))
}
