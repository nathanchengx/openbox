import Foundation
import XCTest
@testable import OboxDriver

// No test using this desktop can request real permissions, capture the display or send events.
final class FakeDesktop: DesktopService {
    var hasScreenPermission = true
    var locked = false
    var accessibility = true
    var canView: Bool { hasScreenPermission && !locked }
    var canControl: Bool { canView && accessibility }
    var viewRequests = 0
    var delayed: ((Data?) -> Void)?
    var sent = [DesktopInput]()

    func requestView() { viewRequests += 1 }
    func requestControl() { XCTFail("Unexpected Accessibility request") }
    func frame(_ completion: @escaping (Data?) -> Void) { delayed = completion }
    func send(_ input: DesktopInput) throws { sent.append(input) }
}

final class ControlTests: XCTestCase {
    func testDeniedStartDoesNotShareOrOfferPairing() {
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        let driver = Driver(desktop: desktop)
        XCTAssertEqual(desktop.viewRequests, 0)
        driver.start()
        XCTAssertEqual(desktop.viewRequests, 1)
        XCTAssertTrue(driver.needsScreenPermission)
        XCTAssertFalse(driver.starting)
        XCTAssertFalse(driver.sharing)
        XCTAssertFalse(driver.paired)
        XCTAssertNil(driver.code)
        XCTAssertTrue(driver.fingerprint.isEmpty)
    }

    func testHostAccessAndLateFrames() throws {
        let desktop = FakeDesktop()
        let runner = AgentRunner(workspace: FileManager.default.temporaryDirectory, searchPaths: [])
        let session = Session(runner: runner, desktop: desktop)
        session.invite()
        let pin = try XCTUnwrap(session.pairing.code)
        let pair = Request(method: "POST", path: "/api/pair", headers: [:],
                           body: try JSONEncoder().encode(["code": pin]))
        var cookie: String?
        session.handle(pair) { cookie = $0.cookie }
        let headers = ["cookie": "__Host-obox=" + (try XCTUnwrap(cookie))]
        let click = Request(method: "POST", path: "/api/input", headers: headers,
                            body: Data(#"{"type":"click","x":0.1,"y":0.9}"#.utf8))
        let frame = Request(method: "GET", path: "/api/frame", headers: headers, body: Data())
        func status(_ request: Request) throws -> Int {
            var reply: Response?
            session.handle(request) { reply = $0 }
            return try XCTUnwrap(reply).status
        }
        func finishCapture(after change: () -> Void) throws -> Response {
            var reply: Response?
            session.handle(frame) { reply = $0 }
            XCTAssertNil(reply)
            let finish = try XCTUnwrap(desktop.delayed)
            desktop.delayed = nil
            change()
            finish(Data([255, 216, 255]))
            return try XCTUnwrap(reply)
        }

        XCTAssertEqual(try status(click), 403)
        XCTAssertEqual(try finishCapture(after: {}).type, "image/jpeg")
        session.allowControl = true
        XCTAssertEqual(try status(click), 200)
        desktop.accessibility = false
        XCTAssertEqual(try status(click), 403)
        desktop.accessibility = true

        XCTAssertEqual(try finishCapture { session.panelVisible = { true } }.status, 503)
        XCTAssertEqual(try status(frame), 403)
        XCTAssertEqual(try status(click), 403)
        session.panelVisible = { false }
        XCTAssertEqual(try finishCapture { desktop.locked = true }.status, 503)
        XCTAssertEqual(try status(frame), 403)
        XCTAssertEqual(try status(click), 403)
        desktop.locked = false
        XCTAssertEqual(try status(click), 200)
        XCTAssertEqual(desktop.sent.count, 2)

        XCTAssertEqual(try finishCapture { session.revoke() }.status, 503)
        XCTAssertEqual(try status(click), 401)
        XCTAssertFalse(session.allowControl)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testAgentToolsOnlyReachTheActivePort() throws {
        var received: [String] = []
        let host = try XCTUnwrap(DesktopPort { input in
            if let decoded = try? JSONDecoder().decode(DesktopInput.self, from: input) {
                received.append(decoded.type)
                return decoded.type == "screenshot" ? Data([255, 216, 255]) : Data([1])
            }
            return nil
        })
        let result = expectation(description: "Local agent bridge")
        let name = host.name
        DispatchQueue.global().async {
            let screen = DesktopTools.call(name, ["name": "screenshot"])
            XCTAssertEqual((screen["content"] as? [[String: String]])?.first?["mimeType"], "image/jpeg")
            let typed = DesktopTools.call(name, ["name": "type_text", "arguments": ["text":"hello"]])
            XCTAssertNil(typed["isError"])
            XCTAssertEqual(DesktopTools.call(name, ["name":"unknown"])["isError"] as? Bool, true)
            result.fulfill()
        }
        wait(for: [result], timeout: 5)
        XCTAssertEqual(received, ["screenshot", "text"])
        withExtendedLifetime(host) {}
    }
}
