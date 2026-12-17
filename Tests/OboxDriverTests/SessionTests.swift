import Foundation
import XCTest
@testable import OboxDriver

final class SessionTests: XCTestCase {
    private let desktop = FakeDesktop()
    private lazy var host = Session(runner: AgentRunner(workspace: FileManager.default.temporaryDirectory,
                                                       searchPaths: []), desktop: desktop)

    private func fetch(_ path: String, _ token: String? = nil, _ body: String? = nil) throws -> Response {
        var result: Response?
        let req = Request(method: body == nil ? "GET" : "POST", path: path,
                          headers: ["cookie": "__Host-obox=" + (token ?? "")], body: Data((body ?? "").utf8))
        host.handle(req) { result = $0 }
        return try XCTUnwrap(result)
    }

    private func pair() throws -> String {
        host.invite()
        let code = try XCTUnwrap(host.pairing.code)
        let response = try fetch("/api/pair", nil, #"{"code":"\#(code)"}"#)
        XCTAssertEqual(response.status, 200)
        return try XCTUnwrap(response.cookie)
    }

    private func state(_ token: String) throws -> [String: Any] {
        let response = try fetch("/api/state", token)
        XCTAssertEqual(response.status, 200)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: response.data) as? [String: Any])
    }

    func testOnlyCurrentInvitationCanPair() throws {
        var pairing = Pairing()
        XCTAssertFalse(pairing.accepts(nil))
        pairing.invite(now: Date().addingTimeInterval(-301))
        XCTAssertNil(pairing.redeem(try XCTUnwrap(pairing.code)))
        pairing.invite()
        let pin = try XCTUnwrap(pairing.code)
        for _ in 0..<5 { XCTAssertNil(pairing.redeem("invalid")) }
        XCTAssertNil(pairing.redeem(pin))
        pairing.invite()
        let valid = try XCTUnwrap(pairing.code)
        let token = try XCTUnwrap(pairing.redeem(valid))
        XCTAssertTrue(pairing.accepts(token))
        XCTAssertNil(pairing.redeem(valid))
        XCTAssertFalse(pairing.accepts("wrong"))
        pairing.invite()
        XCTAssertNil(pairing.code)
    }

    func testScopeAndHeaders() throws {
        let addr = LocalAddress(ip: "192.168.2.4", mask: 0xffffff00)
        XCTAssertTrue(addr.allows("192.168.2.12"))
        XCTAssertFalse(addr.allows("192.168.3.1"))
        XCTAssertFalse(addr.allows("127.0.0.1"))
        XCTAssertFalse(addr.allows("8.8.8.8"))
        XCTAssertFalse(addr.allows("x.local"))
        let shared = LocalAddress(ip: "100.72.1.42", mask: 0xffffffc0)
        XCTAssertTrue(shared.usesSharedRange)
        XCTAssertTrue(shared.allows("100.72.1.39"))
        XCTAssertFalse(shared.allows("100.72.1.72"))
        XCTAssertFalse(LocalAddress(ip: "100.128.0.1", mask: 0xffffff00).usesSharedRange)
        let host = "127.0.0.1:9437"
        let headers = "POST /api/chat HTTP/1.1\r\nHost: \(host)\r\nX-Obox: 1\r\nContent-Type: application/json\r\nContent-Length: 2\r\n"
        func parse(_ text: String) throws -> Request? { try Request.parse(Data(text.utf8)) }
        XCTAssertNil(try parse(headers + "\r\n{"))
        XCTAssertTrue(try XCTUnwrap(parse(headers + "\r\n{}")).isAllowed(hosts: [host]))
        XCTAssertFalse(try XCTUnwrap(parse(headers + "Origin: https://example.org\r\n\r\n{}")).isAllowed(hosts: [host]))
        XCTAssertFalse(try XCTUnwrap(parse(headers + "\r\n{}")).isAllowed(hosts: ["foo:9437"]))
        XCTAssertThrowsError(try parse(headers + "Content-Length: 0\r\n\r\n{}"))
        XCTAssertThrowsError(try parse(headers + "Transfer-Encoding: chunked\r\n\r\n{}"))
        XCTAssertThrowsError(try parse(headers + "\r\n{}junk"))
        XCTAssertThrowsError(try parse(String(repeating: "a", count: 8200)))
    }

    func testControllerServesIconBeforePairing() throws {
        desktop.hasScreenPermission = false
        let icon = try fetch("/obox.png")
        XCTAssertEqual(icon.status, 200)
        XCTAssertEqual(icon.type, "image/png")
        XCTAssertTrue(icon.data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
    }

    func testInvitationAndRedemptionRequireScreenPermission() throws {
        desktop.hasScreenPermission = false
        host.invite()
        XCTAssertNil(host.pairing.code)
        desktop.hasScreenPermission = true
        host.invite()
        let code = try XCTUnwrap(host.pairing.code)
        let body = #"{"code":"\#(code)"}"#
        desktop.hasScreenPermission = false
        let denied = try fetch("/api/pair", nil, body)
        XCTAssertEqual(denied.status, 403)
        XCTAssertNil(denied.cookie)
        XCTAssertFalse(host.pairing.paired)
        XCTAssertNil(host.pairing.code)
        desktop.hasScreenPermission = true
        XCTAssertEqual(try fetch("/api/pair", nil, body).status, 403)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testPanelAndLockPauseViewingWithoutRequiringAnotherCode() throws {
        host.panelVisible = { true }
        let token = try pair()
        host.allowControl = true
        func checkAccess(_ expected: Bool) throws {
            let status = try state(token)
            XCTAssertEqual(status["screen"] as? Bool, expected)
            XCTAssertEqual(status["control"] as? Bool, expected)
        }
        try checkAccess(false)
        host.panelVisible = { false }
        try checkAccess(true)
        desktop.locked = true
        try checkAccess(false)
        desktop.locked = false
        try checkAccess(true)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testRevokedPermissionInvalidatesExistingBrowserImmediately() throws {
        for (path, body) in [("state", nil), ("frame", nil), ("chat", #"{"text":"Hello"}"#), ("input", "{}")] {
            desktop.hasScreenPermission = true
            let token = try pair()
            host.allowControl = true
            desktop.hasScreenPermission = false
            XCTAssertEqual(try fetch("/api/" + path, token, body).status, 401, path)
            XCTAssertFalse(host.pairing.paired)
            XCTAssertFalse(host.allowControl)
            desktop.hasScreenPermission = true
            XCTAssertEqual(try fetch("/api/state", token).status, 401)
        }
        XCTAssertNil(desktop.delayed)
        XCTAssertTrue(desktop.sent.isEmpty)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testLogoutAfterPermissionLossStillExpiresCookie() throws {
        let token = try pair()
        host.allowControl = true
        desktop.hasScreenPermission = false
        XCTAssertEqual(try fetch("/api/logout", "invalid", "{}").status, 401)
        let logout = try fetch("/api/logout", token, "{}")
        XCTAssertEqual(logout.status, 200)
        XCTAssertEqual(logout.cookie, "")
        XCTAssertFalse(host.pairing.paired)
        XCTAssertFalse(host.allowControl)
        host.invite()
        XCTAssertNil(host.pairing.code)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testAuthAndRevocation() throws {
        host.invite()
        for path in ["state", "frame", "input", "chat", "stop", "logout", "clear"] {
            XCTAssertEqual(try fetch("/api/" + path).status, 401)
        }
        let invite = try XCTUnwrap(host.pairing.code)
        let res = try fetch("/api/pair", nil, "{\"code\":\"\(invite)\"}")
        let token = try XCTUnwrap(res.cookie)
        XCTAssertTrue(String(decoding: res.bytes, as: UTF8.self).contains("Secure; HttpOnly; SameSite=Strict"))
        let status = try state(token)
        XCTAssertNil(status["workspace"])
        XCTAssertEqual(status["screen"] as? Bool, true)
        XCTAssertEqual(status["control"] as? Bool, false)
        XCTAssertEqual(try fetch("/api/input", token, "{}").status, 403)
        XCTAssertEqual(try fetch("/api/chat", token, "{}").status, 400)
        XCTAssertEqual(try fetch("/other", token).status, 404)
        host.allowControl = true
        XCTAssertEqual(try fetch("/api/logout", token, "{}").status, 200)
        XCTAssertFalse(host.allowControl)
        let next = try pair()
        XCTAssertNotEqual(next, token)
        XCTAssertEqual(try fetch("/api/state", token).status, 401)
        let reconnected = try state(next)
        XCTAssertEqual(reconnected["screen"] as? Bool, true)
        XCTAssertEqual(reconnected["control"] as? Bool, false)
        XCTAssertEqual(try fetch("/api/input", next, "{}").status, 403)
    }

    func testLocalMessagePort() throws {
        let port = try XCTUnwrap(DesktopPort { data in Data(data.reversed()) })
        let received = expectation(description: "IPC reply")
        let name = port.name
        let input = Data("test".utf8)
        DispatchQueue.global().async {
            XCTAssertEqual(DesktopPort.request(name, input), Data(input.reversed()))
            received.fulfill()
        }
        wait(for: [received], timeout: 5)
        withExtendedLifetime(port) {}
    }
}
