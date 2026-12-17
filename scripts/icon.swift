import AppKit

// Use the checked-in Box Buddy export so building requires only the Mac toolchain.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
let source = NSImage(contentsOfFile: "Resources/BoxBuddy.png")!
for dimension in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let px = dimension * scale
        let file = "icon_\(dimension)x\(dimension)" + (scale == 1 ? "" : "@2x") + ".png"
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep: rep)!
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        let bounds = NSRect(x: 0, y: 0, width: px, height: px)
        // Leave the conventional transparent margin around a macOS application icon.
        let inset = (CGFloat(px) * 0.09).rounded()
        source.draw(in: bounds.insetBy(dx: inset, dy: inset), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(file))
    }
}
