import AppKit
import ApplicationServices
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

struct DesktopInput: Codable {
    var type: String
    var x: Double?
    var y: Double?
    var text: String?
    var key: String?
    var dy: Double?
    var url: String?

    enum Action: Equatable {
        case click(CGPoint, right: Bool, count: Int)
        case scroll(CGPoint?, Int32)
        case text(String)
        case key(CGKeyCode)
    }

    // Validate before converting untrusted floating-point values into event coordinates.
    func action(in bounds: CGRect) throws -> Action {
        func point() throws -> CGPoint {
            guard let x, let y, (0...1).contains(x), (0...1).contains(y),
                  bounds.width >= 1, bounds.height >= 1 else { throw DesktopError.invalid }
            return CGPoint(x: bounds.minX + min(x * bounds.width, bounds.width - 1),
                           y: bounds.minY + min(y * bounds.height, bounds.height - 1))
        }

        switch type {
        case "click", "rightClick", "doubleClick":
            return .click(try point(), right: type == "rightClick", count: type == "doubleClick" ? 2 : 1)
        case "scroll":
            guard let dy, dy.isFinite else { throw DesktopError.invalid }
            let amount = Int32(max(-1200, min(1200, -dy)).rounded())
            return .scroll(x == nil && y == nil ? nil : try point(), amount)
        case "text":
            guard let text, !text.isEmpty, text.utf16.count <= 1024 else { throw DesktopError.invalid }
            return .text(text)
        case "key":
            let codes: [String: CGKeyCode] = [
                "return": 36, "escape": 53, "tab": 48, "delete": 51,
                "up": 126, "down": 125, "left": 123, "right": 124, "space": 49
            ]
            guard let key, let code = codes[key] else { throw DesktopError.invalid }
            return .key(code)
        default:
            throw DesktopError.invalid
        }
    }
}

private enum DesktopError: LocalizedError {
    case invalid, unavailable, event

    var errorDescription: String? {
        switch self {
        case .invalid: return "Invalid desktop input."
        case .unavailable: return "Unlock the Mac and allow screen recording and Accessibility in Open Box Driver."
        case .event: return "macOS could not create this input event."
        }
    }
}

// All public calls and frame completions run on the main thread.
final class Desktop {
    private var waiting: [(Data?) -> Void] = []
    private var lastCapture: TimeInterval = 0
    private var captureTask: Task<Void, Never>?
    private var generation: UInt64 = 0

    private var unlocked: Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              session[kCGSessionOnConsoleKey] as? Bool == true,
              session[kCGSessionLoginDoneKey] as? Bool == true,
              session[kCGSessionUserIDKey] as? UInt32 == getuid(),
              session["CGSSessionScreenIsLocked"] as? Bool != true,
              let foreground = NSWorkspace.shared.frontmostApplication,
              foreground.bundleIdentifier != "com.apple.loginwindow" else { return false }
        return true
    }

    var hasScreenPermission: Bool { CGPreflightScreenCaptureAccess() }
    var canView: Bool { unlocked && hasScreenPermission }
    var hasControlPermission: Bool { CGPreflightPostEventAccess() }
    var canControl: Bool { canView && hasControlPermission }

    // Sample only when an authorized browser frame is ready. No event monitors.
    var pointer: PointerPosition? {
        guard canView, let location = CGEvent(source: nil)?.location else { return nil }
        return PointerPosition(location, in: CGDisplayBounds(CGMainDisplayID()))
    }

    func requestView() { _ = CGRequestScreenCaptureAccess() }
    func requestControl() { _ = CGRequestPostEventAccess() }

    // Share one on-demand capture across simultaneous viewers and the agent.
    // No background recording and no retained image between requests.
    func frame(_ completion: @escaping (Data?) -> Void) {
        guard canView, waiting.count < 8 else { return completion(nil) }
        waiting.append(completion)
        guard waiting.count == 1 else { return }
        let delay = max(0, lastCapture + 0.25 - ProcessInfo.processInfo.systemUptime)
        let batch = generation
        captureTask = Task { @MainActor in
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            guard self.generation == batch else { return }
            guard self.canView else { return self.finish(nil) }
            self.lastCapture = ProcessInfo.processInfo.systemUptime
            let displayID = CGMainDisplayID()
            let image = try? await Self.capture(displayID)
            guard self.generation == batch else { return }
            self.finish(self.canView && CGMainDisplayID() == displayID ? image : nil)
        }
    }

    // A paused or ended session must never supply an image to a later viewer.
    // ScreenCaptureKit can still finish after cancellation, so retire its batch too.
    func invalidateFrames() {
        generation &+= 1
        captureTask?.cancel()
        finish(nil)
    }

    private func finish(_ image: Data?) {
        captureTask = nil
        let batch = generation
        let callbacks = waiting
        waiting.removeAll()
        for callback in callbacks { callback(batch == generation ? image : nil) }
    }

    private static func capture(_ id: CGDirectDisplayID) async throws -> Data? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        try Task.checkCancellation()
        guard let display = content.displays.first(where: { $0.displayID == id }),
              display.width > 0, display.height > 0 else { return nil }
        // Exclude all windows from the driver, including pairing and permission UI.
        let driver = content.applications.filter { $0.processID == getpid() }
        let filter = SCContentFilter(display: display, excludingApplications: driver, exceptingWindows: [])
        let config = SCStreamConfiguration()
        let scale = min(Double(filter.pointPixelScale), 1440 / Double(display.width), 1800 / Double(display.height))
        config.width = max(1, Int(Double(display.width) * scale))
        config.height = max(1, Int(Double(display.height) * scale))
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        try Task.checkCancellation()
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? data as Data : nil
    }

    func send(_ input: DesktopInput) throws {
        guard canControl else { throw DesktopError.unavailable }
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let source = CGEventSource(stateID: .privateState)
        func post(_ event: CGEvent?) throws {
            guard let event else { throw DesktopError.event }
            event.flags = []
            event.post(tap: .cghidEventTap)
        }
        func move(_ point: CGPoint) throws {
            try post(CGEvent(mouseEventSource: source, mouseType: .mouseMoved,
                             mouseCursorPosition: point, mouseButton: .left))
        }
        func type(_ code: CGKeyCode, units: [UInt16] = []) throws {
            for down in [true, false] {
                let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down)
                if !units.isEmpty {
                    event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
                }
                try post(event)
            }
        }

        switch try input.action(in: bounds) {
        case let .click(point, right, count):
            try move(point)
            let pair: [CGEventType] = right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp]
            for n in 1...count {
                for kind in pair {
                    let event = CGEvent(mouseEventSource: source, mouseType: kind, mouseCursorPosition: point,
                                        mouseButton: right ? .right : .left)
                    event?.setIntegerValueField(.mouseEventClickState, value: Int64(n))
                    try post(event)
                }
            }
        case let .scroll(point, amount):
            if let point { try move(point) }
            let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 1,
                                wheel1: amount, wheel2: 0, wheel3: 0)
            if let point { event?.location = point }
            try post(event)
        case let .key(code):
            try type(code)
        case let .text(text):
            // Keep Unicode scalars intact and leave the user's clipboard untouched.
            var units: [UInt16] = []
            for scalar in text.unicodeScalars {
                if units.count + scalar.utf16.count > 20 {
                    try type(0, units: units)
                    units.removeAll(keepingCapacity: true)
                }
                units.append(contentsOf: scalar.utf16)
            }
            try type(0, units: units)
        }
    }
}
