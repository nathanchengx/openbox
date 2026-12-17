import Foundation

/// Quartz display coordinates and Open Box input both use a top-left origin.
struct PointerPosition: Equatable {
    let x: Double
    let y: Double

    init?(x: Double, y: Double) {
        guard (0...1).contains(x), (0...1).contains(y) else { return nil }
        self.x = x
        self.y = y
    }

    init?(_ point: CGPoint, in bounds: CGRect) {
        guard bounds.size.width >= 1, bounds.size.height >= 1,
              bounds.width.isFinite, bounds.height.isFinite, bounds.contains(point) else { return nil }
        self.init(x: (point.x - bounds.minX) / bounds.width, y: (point.y - bounds.minY) / bounds.height)
    }
}

struct PointerFrame: Encodable {
    struct Click: Encodable {
        let id: Int
        let x: Double
        let y: Double
        let count: Int
        let agent: Bool
    }

    let x: Double?
    let y: Double?
    let clicks: [Click]
}

/// Only successful Open Box clicks enter this per-session history. Repeating
/// them briefly lets the browser deduplicate by ID across missed frames.
struct PointerHistory {
    private var nextID = 1
    private var recent: [(expires: ContinuousClock.Instant, click: PointerFrame.Click)] = []

    var isEmpty: Bool { recent.isEmpty }
    mutating func clear() { recent.removeAll() }

    mutating func record(_ input: DesktopInput, agent: Bool, now: ContinuousClock.Instant = .now) {
        guard input.type == "click" || input.type == "rightClick" || input.type == "doubleClick",
              let x = input.x, let y = input.y, let position = PointerPosition(x: x, y: y) else { return }
        let click = PointerFrame.Click(id: nextID, x: position.x, y: position.y,
                                       count: input.type == "doubleClick" ? 2 : 1, agent: agent)
        nextID += 1
        if recent.count == 8 { recent.removeFirst() }
        recent.append((now + .milliseconds(1200), click))
    }

    mutating func frame(_ position: PointerPosition?, now: ContinuousClock.Instant = .now) -> PointerFrame {
        recent.removeAll { $0.expires <= now }
        return PointerFrame(x: position?.x, y: position?.y, clicks: recent.map(\.click))
    }
}
