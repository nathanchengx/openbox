import Foundation
import XCTest
@testable import OboxDriver

final class PointerTests: XCTestCase {
    private let desktop = FakeDesktop()
    private lazy var session = Session(runner: AgentRunner(workspace: FileManager.default.temporaryDirectory,
                                                          searchPaths: []), desktop: desktop)
    private let jpeg = Data([255, 216, 255])
    private let field = "X-Obox-Pointer: "

    private func fetch(_ token: String, path: String = "/api/frame", input: DesktopInput? = nil,
                       image: Bool = true, duringCapture: () -> Void = {}) throws -> Response {
        var response: Response?
        let request = Request(method: input == nil ? "GET" : "POST", path: input == nil ? path : "/api/input",
                              headers: ["cookie": "__Host-obox=" + token],
                              body: try input.map { try JSONEncoder().encode($0) } ?? Data())
        session.handle(request) { response = $0 }
        if let complete = desktop.delayed {
            desktop.delayed = nil
            duringCapture()
            complete(image ? jpeg : nil)
        }
        return try XCTUnwrap(response)
    }

    private func metadata(_ response: Response) throws -> [String: Any] {
        XCTAssertEqual(response.status, 200)
        XCTAssertEqual(response.type, "image/jpeg")
        let bytes = response.bytes
        let boundary = try XCTUnwrap(bytes.range(of: Data("\r\n\r\n".utf8)))
        XCTAssertEqual(bytes[boundary.upperBound...], jpeg)
        let headers = String(decoding: bytes[..<boundary.lowerBound], as: UTF8.self)
            .components(separatedBy: "\r\n")
        XCTAssertTrue(headers.contains("Content-Length: 3"))
        let matches = headers.filter { $0.hasPrefix(field) }
        XCTAssertEqual(matches.count, 1)
        let base64 = String(try XCTUnwrap(matches.first).dropFirst(field.count))
        XCTAssertLessThan(base64.count, 2048)
        let json = try XCTUnwrap(Data(base64Encoded: base64))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: json) as? [String: Any])
    }

    func testMainDisplayCoordinatesExcludeOtherDisplaysAndInvalidLocations() throws {
        let display = CGRect(x: 100, y: -50, width: 1000, height: 500)
        XCTAssertEqual(PointerPosition(CGPoint(x: 100, y: -50), in: display), PointerPosition(x: 0, y: 0))
        XCTAssertEqual(PointerPosition(CGPoint(x: 350, y: 325), in: display), PointerPosition(x: 0.25, y: 0.75))
        for point in [CGPoint(x: 99, y: 0), CGPoint(x: 1100, y: 0), CGPoint(x: 300, y: 450),
                      CGPoint(x: 102, y: -51), CGPoint(x: CGFloat.nan, y: 0), CGPoint(x: 500, y: CGFloat.infinity)] {
            XCTAssertNil(PointerPosition(point, in: display))
        }
        XCTAssertNil(PointerPosition(.zero, in: .zero))
        XCTAssertNil(PointerPosition(.zero, in: CGRect(x: 0, y: 0, width: CGFloat.infinity, height: 10)))
        XCTAssertNil(PointerPosition(x: -1, y: 1))
        XCTAssertNil(PointerPosition(x: 1, y: .nan))
    }

    func testFrameHeaderAllowsMissingPositionAndAlwaysEncodesClicks() throws {
        let token = try pairBrowser(session)
        let absent = try metadata(fetch(token))
        XCTAssertEqual(Set(absent.keys), ["clicks"])
        XCTAssertEqual((absent["clicks"] as? [Any])?.count, 0)
        desktop.position = PointerPosition(x: 0.1, y: 0.95)
        let present = try metadata(fetch(token))
        XCTAssertEqual(Set(present.keys), ["x", "y", "clicks"])
        XCTAssertEqual(present["x"] as? Double, 0.1)
        XCTAssertEqual(present["y"] as? Double, 0.95)
        XCTAssertEqual(desktop.samples, 2)
        XCTAssertEqual(desktop.viewRequests + desktop.controlRequests, 0)
    }

    func testHistoryIsBoundedExpiresAndKeepsIncreasingIDs() throws {
        var history = PointerHistory()
        let now = ContinuousClock.now
        for id in 1...12 {
            history.record(DesktopInput(type: "click", x: Double(id) / 13, y: 0.123456789),
                           agent: id.isMultiple(of: 2), now: now)
        }
        history.record(DesktopInput(type: "rightClick", x: -1, y: 1), agent: false, now: now)
        history.record(DesktopInput(type: "doubleClick", x: 1, y: .nan), agent: false, now: now)
        let frame = history.frame(nil, now: now + .milliseconds(1199))
        XCTAssertEqual(frame.clicks.map(\.id), Array(5...12))
        XCTAssertEqual(frame.clicks.map(\.agent), [false, true, false, true, false, true, false, true])
        let payload = try metadata(Response(status: 200, type: "image/jpeg", data: jpeg, pointer: frame))
        XCTAssertEqual((payload["clicks"] as? [Any])?.count, 8)
        XCTAssertTrue(history.frame(nil, now: now + .milliseconds(1200)).clicks.isEmpty)
        history.clear()
        history.record(DesktopInput(type: "click", x: 0, y: 1), agent: true, now: now + .seconds(2))
        XCTAssertEqual(history.frame(nil, now: now + .seconds(2)).clicks.map(\.id), [13])
    }

    func testOnlySuccessfulClicksAreReportedWithoutOtherInput() throws {
        let token = try pairBrowser(session)
        session.allowControl = true
        desktop.sendError = DriverError("Simulated failure")
        XCTAssertEqual(try fetch(token, input: DesktopInput(type: "click", x: 0, y: 0)).status, 400)
        desktop.sendError = nil
        for input in [DesktopInput(type: "key", key: "tab"), DesktopInput(type: "text", text: "private"),
                      DesktopInput(type: "scroll", dy: 4), DesktopInput(type: "click", x: 0, y: 1),
                      DesktopInput(type: "rightClick", x: 0.5, y: 0.7), DesktopInput(type: "doubleClick", x: 1, y: 0)] {
            XCTAssertEqual(try fetch(token, input: input).status, 200)
        }
        let response = try fetch(token)
        let details = try metadata(response)
        let clicks = try XCTUnwrap(details["clicks"] as? [[String: Any]])
        XCTAssertEqual(clicks.compactMap { $0["id"] as? Int }, [1, 2, 3])
        XCTAssertEqual(clicks.compactMap { $0["x"] as? Double }, [0, 0.5, 1])
        XCTAssertEqual(clicks.compactMap { $0["y"] as? Double }, [1, 0.7, 0])
        XCTAssertEqual(clicks.compactMap { $0["count"] as? Int }, [1, 1, 2])
        XCTAssertEqual(clicks.compactMap { $0["agent"] as? Bool }, [false, false, false])
        for click in clicks { XCTAssertEqual(Set(click.keys), ["id", "x", "y", "count", "agent"]) }
        XCTAssertEqual(try fetch(token).pointer?.clicks.map(\.id), [1, 2, 3])
    }

    func testNoSamplesOnUnauthorizedPausedFailedOrLateFrames() throws {
        let token = try pairBrowser(session)
        func noHeader(_ response: Response, status: Int) {
            XCTAssertEqual(response.status, status)
            XCTAssertNil(response.pointer)
            XCTAssertFalse(String(decoding: response.bytes, as: UTF8.self).contains(field))
        }
        noHeader(try fetch("wrong"), status: 401)
        noHeader(try fetch(token, path: "/api/state"), status: 200)
        noHeader(try fetch(token, path: "/"), status: 200)
        noHeader(try fetch(token, image: false), status: 503)
        session.panelVisible = { true }
        noHeader(try fetch(token), status: 403)
        session.panelVisible = { false }
        noHeader(try fetch(token) { self.session.pauseDesktop() }, status: 503)
        noHeader(try fetch(token) { self.desktop.locked = true }, status: 401)
        desktop.locked = false
        noHeader(try fetch(token), status: 401)
        let next = try pairBrowser(session)
        noHeader(try fetch(next) { self.session.revoke() }, status: 503)
        XCTAssertEqual(desktop.samples, 0)
    }

    func testPauseRevocationAndLossOfControlDiscardClicks() throws {
        let token = try pairBrowser(session)
        let click = DesktopInput(type: "click", x: 0.25, y: 0.4)
        session.allowControl = true
        _ = try fetch(token, input: click)
        session.pauseDesktop()
        XCTAssertEqual(try fetch(token).pointer?.clicks.count, 0)
        _ = try fetch(token, input: click)
        XCTAssertEqual(try fetch(token).pointer?.clicks.first?.id, 2)
        session.allowControl = false
        session.allowControl = true
        XCTAssertEqual(try fetch(token).pointer?.clicks.count, 0)
        _ = try fetch(token, input: click)
        XCTAssertEqual(try fetch(token) { self.desktop.hasControlPermission = false }.pointer?.clicks.count, 0)
        desktop.hasControlPermission = true
        XCTAssertEqual(try fetch(token).pointer?.clicks.count, 0)
        _ = try fetch(token, input: click)
        desktop.hasControlPermission = false
        _ = try fetch(token, path: "/api/state")
        desktop.hasControlPermission = true
        XCTAssertEqual(try fetch(token).pointer?.clicks.count, 0)
        _ = try fetch(token, input: click)
        XCTAssertEqual(try fetch(token) { self.session.panelVisible = { true } }.status, 503)
        session.panelVisible = { false }
        XCTAssertEqual(try fetch(token).pointer?.clicks.count, 0)
        _ = try fetch(token, input: click)
        session.revoke()
        let next = try pairBrowser(session)
        session.allowControl = true
        XCTAssertEqual(try fetch(next).pointer?.clicks.count, 0)
    }
}
