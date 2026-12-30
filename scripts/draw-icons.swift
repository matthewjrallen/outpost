import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("Outpost.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

func draw() {
    let tile = NSBezierPath(roundedRect: NSRect(x: 76, y: 76, width: 872, height: 872), xRadius: 190, yRadius: 190)
    NSColor(srgbRed: 0.06, green: 0.22, blue: 0.32, alpha: 1).setFill()
    tile.fill()
    // A cartridge with a label and exposed contacts.
    let cartridge = NSBezierPath(roundedRect: NSRect(x: 238, y: 206, width: 548, height: 612), xRadius: 56, yRadius: 56)
    NSColor(srgbRed: 0.82, green: 0.96, blue: 0.94, alpha: 1).setFill()
    cartridge.fill()
    NSColor(srgbRed: 0.07, green: 0.54, blue: 0.54, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 288, y: 432, width: 448, height: 330), xRadius: 32, yRadius: 32).fill()
    NSColor.white.setFill()
    NSRect(x: 350, y: 563, width: 156, height: 60).fill()
    NSRect(x: 398, y: 515, width: 60, height: 156).fill()
    for point in [NSPoint(x: 602, y: 554), NSPoint(x: 670, y: 630)] {
        NSBezierPath(ovalIn: NSRect(x: point.x - 32, y: point.y - 32, width: 64, height: 64)).fill()
    }
    NSColor(srgbRed: 0.96, green: 0.68, blue: 0.27, alpha: 1).setFill()
    for i in 0..<8 { NSRect(x: 300 + i * 56, y: 206, width: 32, height: 144).fill() }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                     isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 1024)
        transform.concat()
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        try image.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(name))
    }
}
