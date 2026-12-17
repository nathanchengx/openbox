import Foundation
import XCTest
@testable import OboxDriver

// Exercise the real two-step flow, including local approval, for all session tests.
func pairBrowser(_ session: Session, authority: String = "") throws -> String {
    session.invite()
    let pin = try XCTUnwrap(session.pairing.code)
    let pair = Request(method: "POST", path: "/api/pair", headers: ["host": authority],
                       body: try JSONEncoder().encode(["code": pin]))
    var reply: Response?
    session.handle(pair) { reply = $0 }
    let pending = try XCTUnwrap(reply)
    XCTAssertEqual(pending.status, 202)
    XCTAssertNil(pending.cookie)
    let challenge = try JSONDecoder().decode([String: String].self, from: pending.data)
    let request = try XCTUnwrap(challenge["request"])
    let prompt = try XCTUnwrap(session.pairing.pending)
    XCTAssertEqual(challenge["approval"], prompt.digits)
    session.approve(prompt.id)
    let approval = Request(method: "POST", path: "/api/approval", headers: ["host": authority],
                           body: try JSONEncoder().encode(["request": request]))
    reply = nil
    session.handle(approval) { reply = $0 }
    let approved = try XCTUnwrap(reply)
    XCTAssertEqual(approved.status, 200)
    XCTAssertTrue(String(decoding: approved.bytes, as: UTF8.self).contains("Secure; HttpOnly; SameSite=Strict"))
    let cookie = try XCTUnwrap(approved.cookie)
    XCTAssertNotEqual(cookie, request)
    return cookie
}

final class SessionTests: XCTestCase {
    private let desktop = FakeDesktop()
    private lazy var host = Session(runner: AgentRunner(workspace: FileManager.default.temporaryDirectory,
                                                       searchPaths: []), desktop: desktop)

    private func fetch(_ path: String, _ token: String? = nil, _ body: String? = nil,
                       peer: String = "127.0.0.1") throws -> Response {
        var result: Response?
        let req = Request(method: body == nil ? "GET" : "POST", path: path,
                          headers: ["cookie": "__Host-obox=" + (token ?? "")], body: Data((body ?? "").utf8), peer: peer)
        host.handle(req) { result = $0 }
        return try XCTUnwrap(result)
    }

    private func pair() throws -> String { try pairBrowser(host) }

    private func state(_ token: String) throws -> [String: Any] {
        let response = try fetch("/api/state", token)
        XCTAssertEqual(response.status, 200)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: response.data) as? [String: Any])
    }

    func testOnlyCurrentInvitationCanPair() throws {
        let peer = "192.168.0.2"
        var pairing = Pairing()
        XCTAssertFalse(pairing.accepts(nil, peer: peer))
        pairing.invite(now: Date().addingTimeInterval(-301))
        let old = try XCTUnwrap(pairing.code)
        XCTAssertNil(pairing.begin(old, peer: peer))
        pairing.invite()
        let pin = try XCTUnwrap(pairing.code)
        for _ in 0..<5 { XCTAssertNil(pairing.begin("invalid", peer: peer)) }
        XCTAssertNil(pairing.begin(pin, peer: peer))
        XCTAssertTrue(pairing.expired)
        pairing.invite()
        let valid = try XCTUnwrap(pairing.code)
        let pending = try XCTUnwrap(pairing.begin(valid, peer: peer))
        XCTAssertNil(pairing.code)
        XCTAssertNil(pairing.begin(valid, peer: peer))
        XCTAssertFalse(pairing.paired)
        XCTAssertFalse(pairing.approve(UUID()))
        XCTAssertFalse(pairing.approve(pending.id, now: pairing.expires))
        XCTAssertEqual(pending.digits.count, 4)
    }

    private func requestApproval() throws -> String {
        host.invite()
        let code = try XCTUnwrap(host.pairing.code)
        let reply = try fetch("/api/pair", nil, #"{"code":"\#(code)"}"#)
        XCTAssertNil(reply.cookie)
        XCTAssertEqual(reply.status, 202)
        let info = try JSONDecoder().decode([String: String].self, from: reply.data)
        XCTAssertEqual(info["approval"], host.pairing.pending?.digits)
        let secret = try XCTUnwrap(info["request"])
        XCTAssertEqual(secret.count, 64)
        return secret
    }

    func testApprovalCannotBeForgedTransferredOrReplayed() throws {
        let secret = try requestApproval()
        let prompt = try XCTUnwrap(host.pairing.pending)
        let body = #"{"request":"\#(secret)"}"#
        XCTAssertEqual(try fetch("/api/state", secret).status, 401)
        XCTAssertEqual(try fetch("/api/approval", nil, body).status, 202)
        host.approve(UUID())
        XCTAssertFalse(host.pairing.paired)
        XCTAssertEqual(try fetch("/api/approval", nil, body).status, 202)
        host.approve(prompt.id)
        XCTAssertEqual(try fetch("/api/approval", nil, body, peer: "127.0.0.2").status, 403)
        XCTAssertEqual(try fetch("/api/approval", nil, #"{"request":"bogus"}"#).status, 403)
        XCTAssertEqual(try fetch("/api/state", secret).status, 401)
        let token = try XCTUnwrap(fetch("/api/approval", nil, body).cookie)
        XCTAssertEqual(try fetch("/api/approval", nil, body).status, 403)
        XCTAssertEqual(try fetch("/api/state", token, peer: "127.0.0.2").status, 401)
        XCTAssertEqual(try fetch("/api/state", token).status, 200)
        var lease = host.pairing
        let peer = prompt.peer
        XCTAssertFalse(lease.authenticate(token, peer: peer, now: lease.expires))
        for _ in 1...48 {
            XCTAssertTrue(lease.authenticate(token, peer: peer, now: lease.expires.addingTimeInterval(-300)))
        }
        XCTAssertFalse(lease.authenticate(token, peer: peer, now: Date().addingTimeInterval(8 * 3600)))
    }

    func testApprovalAndSessionStayOnTheOriginalHost() throws {
        let named = "obox.local:9437"
        let direct = "192.168.0.10:9437"
        func issue(_ path: String, _ name: String, body: [String: String]? = nil, cookie: String = "") throws -> Response {
            let req = Request(method: body == nil ? "GET" : "POST", path: "/api/" + path,
                              headers: ["host": name, "cookie": "__Host-obox=" + cookie],
                              body: try JSONEncoder().encode(body))
            var response: Response?
            host.handle(req) { response = $0 }
            return try XCTUnwrap(response)
        }
        host.invite()
        let start = try issue("pair", named, body: ["code": XCTUnwrap(host.pairing.code)])
        let pending = try JSONDecoder().decode([String: String].self, from: start.data)
        let poll = ["request": try XCTUnwrap(pending["request"])]
        host.approve(try XCTUnwrap(host.pairing.pending?.id))
        XCTAssertEqual(try issue("approval", direct, body: poll).status, 401)
        let token = try XCTUnwrap(issue("approval", named, body: poll).cookie)
        XCTAssertEqual(try issue("state", direct, cookie: token).status, 401)
        XCTAssertEqual(try issue("state", named, cookie: token).status, 200)
        XCTAssertEqual(try issue("logout", named, body: [:], cookie: token).status, 200)
        XCTAssertNil(host.browserHost)
        host.invite()
        XCTAssertEqual(try issue("pair", direct, body: ["code": XCTUnwrap(host.pairing.code)]).status, 202)
    }

    func testCancelAndLockInvalidatePendingApproval() throws {
        let secret = try requestApproval()
        let id = try XCTUnwrap(host.pairing.pending?.id)
        let cancel = #"{"request":"\#(secret)","cancel":true}"#
        XCTAssertEqual(try fetch("/api/approval", nil, cancel).status, 200)
        XCTAssertNil(host.pairing.pending)
        let next = try requestApproval()
        host.approve(id)
        XCTAssertEqual(host.pairing.pending?.approved, false)
        let current = try XCTUnwrap(host.pairing.pending?.id)
        desktop.locked = true
        host.approve(current)
        desktop.locked = false
        XCTAssertNil(host.pairing.pending)
        XCTAssertEqual(try fetch("/api/approval", nil, #"{"request":"\#(next)"}"#).status, 403)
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
        XCTAssertFalse(try XCTUnwrap(parse(headers + "\r\n{}")).isAllowed(hosts: [host]))
        XCTAssertTrue(try XCTUnwrap(parse(headers + "Origin: https://\(host)\r\n\r\n{}")).isAllowed(hosts: [host]))
        let get = "GET /api/state HTTP/1.1\r\nHost: \(host)\r\n"
        XCTAssertFalse(try XCTUnwrap(parse(get + "\r\n")).isAllowed(hosts: [host]))
        XCTAssertTrue(try XCTUnwrap(parse(get + "X-Obox: 1\r\n\r\n")).isAllowed(hosts: [host]))
        XCTAssertFalse(try XCTUnwrap(parse(get + "X-Obox: 1\r\nSec-Fetch-Site: cross-site\r\n\r\n")).isAllowed(hosts: [host]))
        XCTAssertThrowsError(try parse(headers + "Extra: x\nInjected: y\r\n\r\n{}"))
        XCTAssertThrowsError(try parse(headers.replacingOccurrences(of: "Length: 2", with: "Length: +2") + "\r\n{}"))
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

    func testPanelKeepsSharingButLockPermanentlyRevokes() throws {
        host.panelVisible = { true }
        let token = try pair()
        host.allowControl = true
        func checkAccess(_ expected: Bool) throws {
            let status = try state(token)
            XCTAssertEqual(status["screen"] as? Bool, true)
            XCTAssertEqual(status["controlPermission"] as? Bool, true)
            XCTAssertEqual(status["inputEnabled"] as? Bool, true)
            XCTAssertEqual(status["control"] as? Bool, expected)
        }
        try checkAccess(false)
        XCTAssertEqual(try state(token)["driverOpen"] as? Bool, true)
        host.panelVisible = { false }
        try checkAccess(true)
        desktop.locked = true
        XCTAssertEqual(try fetch("/api/state", token).status, 401)
        desktop.locked = false
        XCTAssertEqual(try fetch("/api/state", token).status, 401)
        XCTAssertFalse(host.allowControl)
        XCTAssertFalse(host.pairing.paired)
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
        let token = try pair()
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
