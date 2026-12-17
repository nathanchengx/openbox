import AppKit
import XCTest
@testable import OboxDriver

// No test using this desktop can request real permissions, capture the display or send events.
final class FakeDesktop: DesktopService {
    var hasScreenPermission = true
    var locked = false
    var hasControlPermission = true
    var accessibilitySeen = false
    var accessibilityApproved: Bool { accessibilitySeen || hasControlPermission }
    var canView: Bool { hasScreenPermission && !locked }
    var canControl: Bool { canView && hasControlPermission }
    var viewRequests = 0
    var controlRequests = 0
    var delayed: ((Data?) -> Void)?
    var sent = [DesktopInput]()
    var sendError: Error?
    var position: PointerPosition?
    private(set) var samples = 0
    var pointer: PointerPosition? {
        samples += 1
        return position
    }

    func requestView() { viewRequests += 1 }
    func requestControl() { controlRequests += 1 }
    func frame(_ completion: @escaping (Data?) -> Void) { delayed = completion }
    func send(_ input: DesktopInput) throws {
        if let sendError { throw sendError }
        sent.append(input)
    }
}

final class ControlTests: XCTestCase {
    private func isolatedDefaults() throws -> UserDefaults {
        let name = "dev.obox.test.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    func testStaleEventAccessReopensOnceAndVerifiesFreshProcess() throws {
        let defaults = try isolatedDefaults()
        let network = LocalAddress(ip: "192.168.1.8", mask: 0xffffff00)
        let desktop = FakeDesktop()
        desktop.hasControlPermission = false
        let original = Driver(desktop: desktop, networkAddresses: { [network] })
        original.resumePermissionSetup(defaults)
        var attempts = 0
        original.reopenApp = { _ in attempts += 1 }
        original.allowLocalNetwork(network)
        original.setControl(true)
        original.start()
        XCTAssertFalse(original.sharing || original.starting)
        XCTAssertEqual(attempts, 0)
        desktop.accessibilitySeen = true
        original.refreshPermissions()
        original.refreshPermissions()
        XCTAssertEqual(attempts, 1)
        XCTAssertFalse(original.control)
        XCTAssertTrue(original.reopening)
        original.prepareForTermination()

        let fresh = Driver(desktop: FakeDesktop(), networkAddresses: { [network] })
        fresh.resumePermissionSetup(defaults)
        XCTAssertTrue(fresh.control)
        XCTAssertEqual(fresh.address, network)
        XCTAssertFalse(fresh.sharing || fresh.starting || fresh.paired)
        XCTAssertNil(fresh.code)
        let unrelated = Driver(desktop: FakeDesktop(), networkAddresses: { [network] })
        unrelated.resumePermissionSetup(defaults)
        XCTAssertFalse(unrelated.control)
        XCTAssertEqual(unrelated.address, .loopback)
    }

    func testPermissionRelaunchNeverRestoresCanceledExpiredOrDeniedAccess() throws {
        for reason in ["cancel", "stop", "expired", "denied", "failure"] {
            let defaults = try isolatedDefaults()
            let desktop = FakeDesktop()
            desktop.hasControlPermission = false
            let original = Driver(desktop: desktop)
            original.resumePermissionSetup(defaults)
            original.setControl(true)
            if reason == "cancel" { original.setControl(false) }
            if reason == "stop" { original.stop() }
            if reason == "failure" {
                original.reopenApp = { fail in fail() }
                original.restartForPermission()
                XCTAssertNotNil(original.error)
                XCTAssertFalse(original.reopening)
            }
            original.prepareForTermination()
            desktop.hasControlPermission = reason != "denied"
            let fresh = Driver(desktop: desktop)
            fresh.reopenApp = { _ in XCTFail("Restart loop") }
            fresh.resumePermissionSetup(defaults, now: Date().addingTimeInterval(reason == "expired" ? 121 : 0))
            fresh.refreshPermissions()
            XCTAssertFalse(fresh.control || fresh.sharing || fresh.reopening, reason)
        }
    }

    func testScreenRestartPreservesLocalChoiceButDoesNotStartSharing() throws {
        let defaults = try isolatedDefaults()
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        let first = Driver(desktop: desktop)
        first.resumePermissionSetup(defaults)
        first.setControl(true)
        first.requestScreenPermission()
        first.prepareForTermination()
        let fresh = Driver(desktop: FakeDesktop())
        fresh.resumePermissionSetup(defaults)
        XCTAssertTrue(fresh.control && fresh.screenAllowed)
        XCTAssertFalse(fresh.sharing || fresh.paired)
    }

    func testLiveGrantShowsSettingsWithoutDisconnecting() {
        let desktop = FakeDesktop()
        desktop.hasControlPermission = false
        let driver = Driver(desktop: desktop)
        driver.sharing = true
        driver.paired = true
        var shown = 0
        driver.showSetup = { shown += 1 }
        driver.reopenApp = { _ in XCTFail("Unnecessary restart") }
        driver.setControl(true)
        desktop.hasControlPermission = true
        driver.refreshPermissions()
        driver.refreshPermissions()
        XCTAssertEqual(shown, 1)
        XCTAssertTrue(driver.control && driver.sharing && driver.paired)
    }

    @MainActor
    func testPermissionRevocationActionsAreInStatusMenu() throws {
        let local = LocalAddress(ip: "192.168.1.8", mask: 0xffffff00)
        let driver = Driver(desktop: FakeDesktop(), networkAddresses: { [local] })
        let delegate = AppDelegate(driver: driver)
        driver.setControl(true)
        driver.allowLocalNetwork(local)
        let menu = delegate.statusMenu()
        XCTAssertEqual(menu.items.prefix(2).map(\.title), ["Disable Mouse and Keyboard", "Disable Local Network"])
        for item in menu.items.prefix(2) {
            XCTAssertTrue(item.target === delegate)
            let action = try XCTUnwrap(item.action)
            XCTAssertTrue(NSApplication.shared.sendAction(action, to: item.target, from: item))
        }
        XCTAssertFalse(driver.control)
        XCTAssertEqual(driver.address, .loopback)
    }

    @MainActor
    func testStatusMenuKeepsAppActionsOutsideSetup() {
        let driver = Driver(desktop: FakeDesktop())
        let delegate = AppDelegate(driver: driver)
        for enabled in [false, true] {
            driver.login = enabled
            let items = delegate.statusMenu().items
            XCTAssertEqual(items.map(\.title), ["Open at Login", "", "Quit Open Box"])
            XCTAssertEqual(items.first?.state, enabled ? .on : .off)
            XCTAssertTrue(items.first?.target === delegate)
            XCTAssertEqual(items.last?.action, #selector(NSApplication.terminate(_:)))
        }
    }

    func testScreenAllowIsIndependentOfSharingAndComputerUse() {
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        let driver = Driver(desktop: desktop)
        driver.requestScreenPermission()
        XCTAssertTrue(driver.needsScreenPermission)
        XCTAssertFalse(driver.screenAllowed)
        XCTAssertNil(driver.code)
        desktop.hasScreenPermission = true
        driver.requestScreenPermission()
        XCTAssertTrue(driver.screenAllowed)
        XCTAssertFalse(driver.needsScreenPermission)
        XCTAssertEqual(desktop.viewRequests, 1)
        XCTAssertEqual(desktop.controlRequests, 0)
        XCTAssertFalse(driver.control)
        XCTAssertFalse(driver.starting)
        XCTAssertFalse(driver.sharing)
        XCTAssertNil(driver.code)
        XCTAssertTrue(driver.fingerprint.isEmpty)
    }

    func testComputerUseBeforeSharingNeedsExplicitConsent() {
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        let driver = Driver(desktop: desktop)
        XCTAssertFalse(driver.screenAllowed)
        XCTAssertFalse(driver.control)
        driver.setControl(true)
        XCTAssertTrue(driver.control)
        XCTAssertFalse(driver.sharing)
        XCTAssertFalse(driver.starting)
        XCTAssertNil(driver.code)
        XCTAssertEqual(desktop.viewRequests, 0)
        XCTAssertEqual(desktop.controlRequests, 0)
        driver.setControl(false)
        XCTAssertFalse(driver.control)
        driver.setControl(true)
        driver.stop()
        XCTAssertFalse(driver.control)
    }

    func testPendingAllowCompletesButRevocationRequiresFreshOptIn() {
        let desktop = FakeDesktop()
        desktop.hasControlPermission = false
        let driver = Driver(desktop: desktop)
        XCTAssertEqual(desktop.controlRequests, 0)
        driver.setControl(true)
        XCTAssertEqual(desktop.controlRequests, 1)
        XCTAssertTrue(driver.needsControlPermission)
        XCTAssertFalse(driver.control)
        desktop.hasControlPermission = true
        driver.refreshPermissions()
        XCTAssertFalse(driver.needsControlPermission)
        XCTAssertTrue(driver.control)
        desktop.locked = true
        driver.refreshPermissions()
        XCTAssertTrue(driver.control)
        desktop.hasControlPermission = false
        driver.refreshPermissions()
        XCTAssertFalse(driver.control)
        desktop.hasControlPermission = true
        driver.refreshPermissions()
        XCTAssertFalse(driver.control)
        XCTAssertEqual(desktop.controlRequests, 1)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testCancelledStoppedOrExpiredRequestCannotEnableControl() {
        for action in ["cancel", "stop", "expire"] {
            let desktop = FakeDesktop()
            desktop.hasControlPermission = false
            let driver = Driver(desktop: desktop)
            driver.setControl(true)
            if action == "cancel" { driver.setControl(false) }
            if action == "stop" { driver.stop() }
            desktop.hasControlPermission = true
            driver.refreshPermissions(now: Date().addingTimeInterval(action == "expire" ? 121 : 0))
            XCTAssertFalse(driver.control, action)
            XCTAssertFalse(driver.needsControlPermission, action)
        }
    }

    func testLostScreenPermissionCancelsSharingAndControl() {
        let desktop = FakeDesktop()
        let driver = Driver(desktop: desktop)
        XCTAssertTrue(driver.screenAllowed)
        driver.setControl(true)
        driver.sharing = true
        desktop.hasScreenPermission = false
        driver.refreshPermissions()
        XCTAssertFalse(driver.sharing)
        XCTAssertFalse(driver.screenAllowed)
        XCTAssertFalse(driver.control)
        XCTAssertTrue(driver.needsScreenPermission)
        desktop.hasScreenPermission = true
        driver.refreshPermissions()
        XCTAssertFalse(driver.sharing)
        XCTAssertFalse(driver.control)
        XCTAssertFalse(driver.needsScreenPermission)
        XCTAssertTrue(driver.screenAllowed)
        XCTAssertEqual(desktop.viewRequests, 0)
    }

    func testDeniedStartDoesNotShareOrOfferPairing() {
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        let driver = Driver(desktop: desktop)
        XCTAssertEqual(desktop.viewRequests, 0)
        driver.setControl(true)
        driver.start()
        XCTAssertFalse(driver.control)
        XCTAssertEqual(desktop.viewRequests, 1)
        XCTAssertTrue(driver.needsScreenPermission)
        XCTAssertFalse(driver.starting)
        XCTAssertFalse(driver.sharing)
        XCTAssertFalse(driver.paired)
        XCTAssertNil(driver.code)
        XCTAssertTrue(driver.fingerprint.isEmpty)
    }

    func testLockCancelsPendingStartupAndActiveSharing() {
        for starting in [true, false] {
            let desktop = FakeDesktop()
            let network = LocalAddress(ip: "192.168.0.5", mask: 0xffffff00)
            let driver = Driver(desktop: desktop, networkAddresses: { [network] })
            driver.allowLocalNetwork(network)
            driver.setControl(true)
            driver.starting = starting
            driver.sharing = !starting
            driver.paired = !starting
            driver.fingerprint = "example"
            desktop.locked = true
            driver.refreshPermissions()
            desktop.locked = false
            driver.refreshPermissions()
            XCTAssertFalse(driver.sharing || driver.starting || driver.paired || driver.control)
            XCTAssertEqual(driver.address, .loopback)
            XCTAssertTrue(driver.fingerprint.isEmpty)
            XCTAssertFalse(driver.needsScreenPermission)
        }
    }

    func testHostAccessAndLateFrames() throws {
        let desktop = FakeDesktop()
        let runner = AgentRunner(workspace: FileManager.default.temporaryDirectory, searchPaths: [])
        let session = Session(runner: runner, desktop: desktop)
        let headers = ["cookie": "__Host-obox=" + (try pairBrowser(session))]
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
        desktop.hasControlPermission = false
        XCTAssertEqual(try status(click), 403)
        desktop.hasControlPermission = true

        XCTAssertEqual(try finishCapture { session.panelVisible = { true } }.status, 200)
        XCTAssertEqual(try finishCapture(after: {}).status, 200)
        XCTAssertEqual(try status(click), 403)
        session.panelVisible = { false }
        XCTAssertEqual(try finishCapture { session.pauseDesktop() }.status, 503)
        XCTAssertEqual(try finishCapture { desktop.locked = true }.status, 401)
        XCTAssertFalse(session.pairing.paired)
        XCTAssertEqual(try status(frame), 401)
        XCTAssertEqual(try status(click), 401)
        desktop.locked = false
        XCTAssertEqual(try status(click), 401)
        XCTAssertEqual(desktop.sent.count, 1)
        XCTAssertFalse(session.allowControl)
        XCTAssertEqual(desktop.controlRequests, 0)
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
