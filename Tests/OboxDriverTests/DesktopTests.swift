import XCTest
@testable import OboxDriver

// Exercise the wire protocol without recording a screen or posting any events.
final class DesktopTests: XCTestCase {
    private let bounds = CGRect(x: -1440, y: 20, width: 1440, height: 900)

    func testMacAppAndBrowserTargetsAreStructured() throws {
        let chrome = try XCTUnwrap(MacLaunch(.init(type: "open_app", text: "Chrome")))
        let link = try XCTUnwrap(MacLaunch(.init(type: "open_website", url: "https://www.facebook.com/")))
        XCTAssertEqual(link.applicationURL, chrome.applicationURL)
        if FileManager.default.fileExists(atPath: "/Applications/Google Chrome.app") {
            XCTAssertEqual(Bundle(url: try XCTUnwrap(link.applicationURL))?.bundleIdentifier, "com.google.Chrome")
        }
        for app in ["Finder", "TextEdit", "Notes"] {
            XCTAssertNotNil(MacLaunch.app(app).applicationURL)
        }
        for bad in ["", "/tmp/app", "../app", "https:bad", "A\nB", String(repeating: "a", count: 129)] {
            XCTAssertNil(DesktopTools.validatedInput("open_app", arguments: ["text": bad]))
        }
        XCTAssertNil(DesktopTools.validatedInput("open_app", arguments: ["text": "Notes", "args": ["file"]]))
        XCTAssertNil(MacLaunch(.init(type: "open_website", url: "file:///tmp/test")))
    }

    func testMacGesturesAndShortcuts() throws {
        func action(_ tool: String, _ args: [String: Any]) throws -> DesktopInput.Action {
            let data = try XCTUnwrap(DesktopTools.validatedInput(tool, arguments: args))
            return try JSONDecoder().decode(DesktopInput.self, from: data).action(in: bounds)
        }
        let coords = ["x": 0.5, "y": 0.5]
        let here = CGPoint(x: -720, y: 470)
        XCTAssertEqual(try action("move", coords), .move(here))
        XCTAssertEqual(try action("right_click", coords), .click(here, right: true, count: 1))
        XCTAssertEqual(try action("double_click", coords), .click(here, right: false, count: 2))
        XCTAssertEqual(try action("drag", ["x": 0.5, "y": 0.5, "endX": 1, "endY": 1]),
                       .drag(here, CGPoint(x: -1, y: 919)))
        XCTAssertNil(DesktopTools.validatedInput("drag", arguments: ["x": 0, "y": 0, "endX": 1.1, "endY": 0]))
        XCTAssertEqual(try action("shortcut", ["key": "cmd+shift+n"]), .shortcut(45, [.maskCommand, .maskShift]))
        XCTAssertEqual(try action("shortcut", ["key": "cmd+l"]), .shortcut(37, .maskCommand))
        for bad in ["cmd", "cmd+", "alt+a", "cmd+cmd+a", "cmd+bogus", "a"] {
            XCTAssertNil(DesktopTools.validatedInput("shortcut", arguments: ["key": bad]))
        }
    }

    func testImageCoordinatesStayOnTargetDisplay() throws {
        let click = DesktopInput(type: "click", x: 0, y: 0)
        XCTAssertEqual(try click.action(in: bounds),
                       .click(CGPoint(x: -1440, y: 20), right: false, count: 1))
        let middle = DesktopInput(type: "doubleClick", x: 0.5, y: 0.5)
        XCTAssertEqual(try middle.action(in: bounds),
                       .click(CGPoint(x: -720, y: 470), right: false, count: 2))
        let edge = DesktopInput(type: "rightClick", x: 1, y: 1)
        XCTAssertEqual(try edge.action(in: bounds),
                       .click(CGPoint(x: -1, y: 919), right: true, count: 1))
    }

    func testInputBoundsAndProtocol() throws {
        let wire = Data(#"{"type":"scroll","dy":54,"x":0.5,"y":0.5}"#.utf8)
        let scroll = try JSONDecoder().decode(DesktopInput.self, from: wire)
        XCTAssertEqual(try scroll.action(in: bounds), .scroll(CGPoint(x: -720, y: 470), -54))
        XCTAssertEqual(try DesktopInput(type: "scroll", dy: -1e30).action(in: bounds), .scroll(nil, 1200))
        XCTAssertEqual(try DesktopInput(type: "key", key: "return").action(in: bounds), .key(36))
        XCTAssertEqual(try DesktopInput(type: "text", text: "hello 🪴").action(in: bounds), .text("hello 🪴"))
    }

    func testMalformedInputRejectedBeforePostingEvents() {
        let invalid: [DesktopInput] = [
            .init(type: "click", x: 0),
            .init(type: "click", x: -0.01, y: 0.2),
            .init(type: "doubleClick", x: 1.2, y: 1),
            .init(type: "rightClick", x: .nan, y: 0),
            .init(type: "scroll", x: 1, dy: 4),
            .init(type: "scroll", dy: .infinity),
            .init(type: "key", key: "custom"),
            .init(type: "text", text: String(repeating: "a", count: 1025)),
            .init(type: "unsupported")
        ]
        for input in invalid { XCTAssertThrowsError(try input.action(in: bounds)) }
    }
}
