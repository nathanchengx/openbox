import Foundation
import XCTest
@testable import OboxDriver

final class SessionTests: XCTestCase {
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
        let runner = AgentRunner(workspace: FileManager.default.temporaryDirectory, searchPaths: [])
        let host = Session(runner: runner, desktop: Desktop())
        var response: Response?
        host.handle(Request(method: "GET", path: "/obox.png", headers: [:], body: Data())) { response = $0 }
        let icon = try XCTUnwrap(response)
        XCTAssertEqual(icon.status, 200)
        XCTAssertEqual(icon.type, "image/png")
        XCTAssertTrue(icon.data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]))
    }

    func testAuthAndRevocation() throws {
        let runner = AgentRunner(workspace: FileManager.default.temporaryDirectory, searchPaths: [])
        let host = Session(runner: runner, desktop: Desktop())
        host.invite()
        func fetch(_ path: String, _ token: String? = nil, _ body: String? = nil) throws -> Response {
            var result: Response?
            let req = Request(method: body == nil ? "GET" : "POST", path: path,
                              headers: ["cookie": "__Host-obox=" + (token ?? "")], body: Data((body ?? "").utf8))
            host.handle(req) { result = $0 }
            return try XCTUnwrap(result)
        }
        for path in ["state", "frame", "input", "chat", "stop", "logout", "clear"] {
            XCTAssertEqual(try fetch("/api/" + path).status, 401)
        }
        let invite = try XCTUnwrap(host.pairing.code)
        let res = try fetch("/api/pair", nil, "{\"code\":\"\(invite)\"}")
        let token = try XCTUnwrap(res.cookie)
        XCTAssertTrue(String(decoding: res.bytes, as: UTF8.self).contains("Secure; HttpOnly; SameSite=Strict"))
        XCTAssertEqual(try fetch("/api/state", token).status, 200)
        XCTAssertEqual(try fetch("/api/frame", token).status, 403)
        XCTAssertEqual(try fetch("/api/input", token, "{}").status, 403)
        XCTAssertEqual(try fetch("/api/chat", token, "{}").status, 400)
        XCTAssertEqual(try fetch("/other", token).status, 404)
        XCTAssertEqual(try fetch("/api/logout", token, "{}").status, 200)
        XCTAssertEqual(try fetch("/api/state", token).status, 401)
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
