import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let pixels = size * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let factor = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
        let base = NSBezierPath(roundedRect: rect, xRadius: 190, yRadius: 190)
        NSGradient(starting: NSColor(srgbRed: 0.06, green: 0.13, blue: 0.34, alpha: 1),
                   ending: NSColor(srgbRed: 0.20, green: 0.46, blue: 0.99, alpha: 1))!.draw(in: base, angle: 65)
        for (x, y) in [(314, 462), (512, 650), (710, 390)] {
            let track = NSRect(x: x-25, y: 252, width: 50, height: 520)
            NSColor.white.withAlphaComponent(0.34).setFill()
            NSBezierPath(roundedRect: track, xRadius: 25, yRadius: 25).fill()
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: x-25, y: 252, width: 50, height: y-252),
                         xRadius: 25, yRadius: 25).fill()
            NSBezierPath(ovalIn: NSRect(x: x-72, y: y-72, width: 144, height: 144)).fill()
        }
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(file))
    }
}
