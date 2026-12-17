import Foundation
import XCTest
@testable import OboxDriver

final class ControlTests: XCTestCase {
    private final class FakeDesktop: DesktopService {
        var canView = true
        var canControl = true
        var delayed: ((Data?) -> Void)?
        var sent = [DesktopInput]()
        func frame(_ completion: @escaping (Data?) -> Void) { delayed = completion }
        func send(_ input: DesktopInput) throws { sent.append(input) }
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
        func sendClick(_ expected: Int) {
            session.handle(click) { XCTAssertEqual($0.status, expected) }
        }
        sendClick(403)
        session.shareScreen = true
        sendClick(403)
        session.allowControl = true
        sendClick(200)
        session.panelVisible = { true }
        sendClick(403)
        session.panelVisible = { false }
        desktop.canControl = false
        sendClick(403)
        XCTAssertEqual(desktop.sent.count, 1)
        let frame = Request(method: "GET", path: "/api/frame", headers: headers, body: Data())
        var reply: Response?
        session.handle(frame) { reply = $0 }
        XCTAssertNil(reply)
        session.revoke()
        desktop.delayed?(Data([255, 216, 255]))
        XCTAssertEqual(reply?.status, 503)
        sendClick(401)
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
