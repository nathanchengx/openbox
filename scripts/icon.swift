import AppKit

// Rebuild the native icon from the same open-box geometry as the browser.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for dimension in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let px = dimension * scale
        let file = "icon_\(dimension)x\(dimension)" + (scale == 1 ? "" : "@2x") + ".png"
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let factor = CGFloat(px) / 52
        let transform = NSAffineTransform()
        transform.translateX(by: 6 * factor, yBy: 46 * factor)
        transform.scaleX(by: factor, yBy: -factor)
        transform.concat()
        NSColor(calibratedWhite: 0.98, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: -3, y: -3, width: 46, height: 46), xRadius: 11, yRadius: 11).fill()
        func face(_ hex: Int, _ vertices: [(Int, Int)]) {
            let path = NSBezierPath()
            for (i, p) in vertices.enumerated() {
                let point = NSPoint(x: p.0, y: p.1)
                if i == 0 { path.move(to: point) } else { path.line(to: point) }
            }
            path.close()
            NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
                    blue: CGFloat(hex & 255) / 255, alpha: 1).set()
            path.lineWidth = 0.1
            path.fill()
            path.stroke()
        }
        face(0xad3409, [(5,16),(20,8),(20,24)])
        face(0xd9480c, [(35,16),(20,8),(20,24)])
        face(0xff9f62, [(5,16),(1,10),(16,2),(20,8)])
        face(0xff823a, [(35,16),(39,10),(24,2),(20,8)])
        face(0xff651e, [(5,16),(20,24),(20,38),(5,30)])
        face(0xf14308, [(35,16),(20,24),(20,38),(35,30)])
        NSGraphicsContext.restoreGraphicsState()
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent(file))
    }
}
