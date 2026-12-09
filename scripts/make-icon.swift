import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = NSRect(x: 0, y: 0, width: pixels, height: pixels)
        let inset = rect.insetBy(dx: CGFloat(pixels) * 0.08, dy: CGFloat(pixels) * 0.08)
        let path = NSBezierPath(roundedRect: inset, xRadius: CGFloat(pixels) * 0.19, yRadius: CGFloat(pixels) * 0.19)
        NSGradient(starting: NSColor(red: 0.18, green: 0.53, blue: 1, alpha: 1), ending: NSColor(red: 0.12, green: 0.25, blue: 0.80, alpha: 1))!.draw(in: path, angle: -65)
        let config = NSImage.SymbolConfiguration(pointSize: CGFloat(pixels) * 0.5, weight: .medium)
            .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
        let symbol = NSImage(systemSymbolName: "cursorarrow.click.2", accessibilityDescription: nil)!.withSymbolConfiguration(config)!
        let symbolSize = symbol.size
        symbol.draw(in: NSRect(x: (CGFloat(pixels) - symbolSize.width) / 2, y: (CGFloat(pixels) - symbolSize.height) / 2, width: symbolSize.width, height: symbolSize.height))
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using: .png, properties: [:])!.write(to: output.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
