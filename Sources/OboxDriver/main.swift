import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let driver = Driver()
    private var item: NSStatusItem!
    private var window: NSWindow!

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        driver.updateIcon = { [weak self] sharing in
            let label = sharing ? "Obox Driver sharing" : "Obox Driver"
            self?.item.button?.image = NSImage(systemSymbolName: sharing ? "shippingbox.fill" : "shippingbox",
                                               accessibilityDescription: label)
            self?.item.button?.toolTip = label
        }
        driver.updateIcon(false)
        let view = NSHostingController(rootView: DriverView(driver: driver))
        view.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        window = NSWindow(contentViewController: view)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.title = "Obox Driver"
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
