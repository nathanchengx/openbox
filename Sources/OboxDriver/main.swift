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

@MainActor
func makeDriverWindow(_ driver: Driver) -> NSWindow {
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 380),
                          styleMask: [.titled, .closable], backing: .buffered, defer: false)
    window.titleVisibility = .hidden
    window.titlebarAppearsTransparent = true
    window.title = "Open Box Driver"
    window.isReleasedWhenClosed = false
    window.isMovableByWindowBackground = true

    // Let the fixed-width content determine height in one direction. Giving
    // AppKit both min and max constraints can feed title bar changes back
    // into SwiftUI layout when a permission message appears or disappears.
    let content = DriverView(driver: driver).background {
        GeometryReader { [weak window] geometry in
            Color.clear.onChange(of: geometry.size, initial: true) { _, size in
                DispatchQueue.main.async {
                    guard let window, let view = window.contentView else { return }
                    let target = NSSize(width: ceil(size.width), height: ceil(size.height))
                    if view.frame.size != target { window.setContentSize(target) }
                }
            }
        }
    }
    let host = NSHostingView(rootView: content)
    host.sizingOptions = []
    window.contentView = host
    return window
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let driver: Driver
    private var item: NSStatusItem!
    private var window: NSWindow!

    init(driver: Driver = Driver()) {
        self.driver = driver
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        driver.updateIcon = { [weak self] sharing in
            let label = sharing ? "Open Box Driver sharing" : "Open Box Driver"
            let icon = menuIcon(sharing: sharing)
            icon.accessibilityDescription = label
            self?.item.button?.image = icon
            self?.item.button?.toolTip = label + " · Right-click for permissions, Open at Login and Quit"
        }
        driver.updateIcon(false)
        window = makeDriverWindow(driver)
        driver.hidePanel = { [weak self] in self?.window.orderOut(nil) }
        driver.panelVisible = { [weak self] in self?.window.isVisible == true }
        driver.showRequest = { [weak self] in self?.window.orderFront(nil) }
        driver.showSetup = { [weak self] in self?.show() }
        driver.reopenApp = { failed in
            // Wait until Launch Services has started this exact bundle before
            // closing the old instance. Never leave the user without a Driver.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            configuration.activates = true
            NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, error in
                DispatchQueue.main.async {
                    guard error == nil, let app, !app.isTerminated,
                          app.processIdentifier != getpid() else { failed(); return }
                    NSApp.terminate(nil)
                }
            }
        }
        driver.resumePermissionSetup(.standard)
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(endSharing(_:)), name: event, object: nil)
        }
        // CGSession is also checked when handling requests and in the refresh timer.
        DistributedNotificationCenter.default().addObserver(self, selector: #selector(endSharing(_:)),
            name: Notification.Name("com.apple.screenIsLocked"), object: nil, suspensionBehavior: .deliverImmediately)
        window.center()
        show()
    }

    @objc private func endSharing(_ notification: Notification) { driver.stop() }

    func applicationWillTerminate(_ notification: Notification) { driver.prepareForTermination() }
    func applicationDidBecomeActive(_ notification: Notification) { driver.refreshPermissions() }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        show()
        return true
    }

    @objc private func toggleLogin() {
        driver.setLogin(!driver.login)
        if driver.error != nil { show() }
    }

    @objc private func disableControl() { driver.setControl(false) }
    @objc private func disableNetwork() { driver.turnOffLocalNetwork() }

    func statusMenu() -> NSMenu {
        let menu = NSMenu()
        if driver.control {
            menu.addItem(withTitle: "Disable Mouse and Keyboard", action: #selector(disableControl), keyEquivalent: "").target = self
        }
        if driver.address != .loopback {
            let title = driver.sharing || driver.starting ? "Stop Sharing and Disable Local Network" : "Disable Local Network"
            menu.addItem(withTitle: title, action: #selector(disableNetwork), keyEquivalent: "").target = self
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        let login = menu.addItem(withTitle: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = driver.login ? .on : .off
        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: "Quit Open Box", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        return menu
    }

    @objc private func toggle() {
        if let event = NSApp.currentEvent, let button = item.button,
           event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            statusMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY), in: button)
            return
        }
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
