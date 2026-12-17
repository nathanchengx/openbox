import AppKit
import SwiftUI

// A monochrome Box Buddy for the menu bar. The carton fills while sharing.
private func menuIcon(sharing: Bool) -> NSImage {
    let image = NSImage(size: NSSize(width: 18, height: 18), flipped: true) { _ in
        guard let context = NSGraphicsContext.current?.cgContext else { return false }
        NSColor.black.set()
        context.saveGState()
        context.translateBy(x: 9, y: 5)
        context.rotate(by: -7 * .pi / 180)
        NSBezierPath(roundedRect: NSRect(x: -5.5, y: -4.25, width: 11, height: 9), xRadius: 3, yRadius: 3).fill()
        context.setBlendMode(.clear)
        for x in [-3.1, 1.3] {
            NSBezierPath(roundedRect: NSRect(x: x, y: -1.9, width: 1.8, height: 3.2), xRadius: 0.9, yRadius: 0.9).fill()
        }
        context.restoreGState()

        func shape(_ points: [(CGFloat, CGFloat)]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points.map { CGPoint(x: $0, y: $1) })
            path.closeSubpath()
            return path
        }
        let box = shape([(2.5, 8), (15.5, 8), (15.5, 14), (9, 17), (2.5, 14)])
        let flaps = shape([(0.5, 9.5), (2.5, 7), (9, 9.6), (15.5, 7), (17.5, 9.5), (11, 12.2), (9, 10), (7, 12.2)])
        context.setLineJoin(.round)
        context.setLineWidth(1.5)
        context.addPath(box)
        context.drawPath(using: sharing ? .fillStroke : .stroke)
        context.addPath(flaps)
        context.setBlendMode(.clear)
        context.setLineWidth(2.3)
        context.strokePath()
        context.setBlendMode(.normal)
        context.addPath(flaps)
        context.fillPath()
        return true
    }
    image.isTemplate = true
    return image
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let driver = Driver()
    private var item: NSStatusItem!
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        driver.updateIcon = { [weak self] sharing in
            let label = sharing ? "Open Box Driver sharing" : "Open Box Driver"
            let icon = menuIcon(sharing: sharing)
            icon.accessibilityDescription = label
            self?.item.button?.image = icon
            self?.item.button?.toolTip = label
        }
        driver.updateIcon(false)
        let view = NSHostingController(rootView: DriverView(driver: driver))
        view.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        window = NSWindow(contentViewController: view)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.title = "Open Box Driver"
        window.isReleasedWhenClosed = false
        window.isMovableByWindowBackground = true
        driver.hidePanel = { [weak self] in self?.window.orderOut(nil) }
        driver.panelVisible = { [weak self] in self?.window.isVisible == true }
        window.center()
        show()
    }

    func applicationWillTerminate(_ notification: Notification) { driver.stop() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    @objc private func toggle() {
        if window.isKeyWindow { window.orderOut(nil) } else { show() }
    }

    private func show() {
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

if CommandLine.arguments.dropFirst().first == "--desktop-tools" {
    DesktopTools.run()
} else {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let delegate = AppDelegate()
    app.delegate = delegate
    withExtendedLifetime(delegate) { app.run() }
}
