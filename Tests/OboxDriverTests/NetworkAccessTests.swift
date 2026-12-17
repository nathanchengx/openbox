import XCTest
@testable import OboxDriver

final class NetworkAccessTests: XCTestCase {
    private let home = LocalAddress(ip: "192.168.1.10", mask: 0xffffff00)
    private let shared = LocalAddress(ip: "100.72.1.42", mask: 0xffffffc0)

    func testRequiresLocalChoiceEvenForOnePrivateAddress() {
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        desktop.hasControlPermission = false
        let networks = [home]
        let driver = Driver(desktop: desktop, networkAddresses: { networks })
        XCTAssertEqual(driver.address, .loopback)
        XCTAssertEqual(driver.singlePrivateNetwork, home)
        driver.allowLocalNetwork(home)
        XCTAssertEqual(driver.address, home)
        XCTAssertFalse(driver.starting)
        XCTAssertFalse(driver.sharing)
        XCTAssertNil(driver.code)
        XCTAssertFalse(driver.control)
        XCTAssertEqual(desktop.viewRequests, 0)
        XCTAssertEqual(desktop.controlRequests, 0)
        driver.turnOffLocalNetwork()
        XCTAssertEqual(driver.address, .loopback)
        XCTAssertEqual(driver.url, "https://127.0.0.1:9437")
        driver.refreshNetwork()
        XCTAssertEqual(driver.address, .loopback)
    }

    func testSharedMultipleAndUnavailableNetworksNeedExplicitChoice() {
        var networks = [shared]
        let driver = Driver(desktop: FakeDesktop(), networkAddresses: { networks })
        XCTAssertNil(driver.singlePrivateNetwork)
        networks.append(home)
        driver.refreshNetwork()
        XCTAssertNil(driver.singlePrivateNetwork)
        networks = [home]
        driver.allowLocalNetwork(shared)
        XCTAssertEqual(driver.address, .loopback)
        XCTAssertNotNil(driver.error)
        driver.allowLocalNetwork(home)
        XCTAssertEqual(driver.address, home)
        XCTAssertNil(driver.error)
        networks = []
        XCTAssertFalse(driver.refreshNetwork())
        XCTAssertNil(driver.singlePrivateNetwork)
        XCTAssertEqual(driver.address, .loopback)
    }

    func testTurnOffResetsPendingOrActiveSession() {
        let networks = [home, shared]
        for starting in [true, false] {
            let driver = Driver(desktop: FakeDesktop(), networkAddresses: { networks })
            driver.allowLocalNetwork(shared)
            driver.setControl(true)
            driver.starting = starting
            driver.sharing = !starting
            driver.paired = !starting
            driver.code = "000000"
            driver.allowLocalNetwork(home)
            XCTAssertEqual(driver.address, shared)
            driver.turnOffLocalNetwork()
            XCTAssertEqual(driver.address, .loopback)
            XCTAssertFalse(driver.starting)
            XCTAssertFalse(driver.sharing)
            XCTAssertFalse(driver.paired)
            XCTAssertFalse(driver.control)
            XCTAssertNil(driver.code)
        }
    }

    func testNoFallbackToDifferentNetworkOnChange() {
        var networks = [home, shared]
        let driver = Driver(desktop: FakeDesktop(), networkAddresses: { networks })
        driver.allowLocalNetwork(home)
        driver.sharing = true
        networks = [LocalAddress(ip: home.ip, mask: 0xffffff80), shared]
        XCTAssertFalse(driver.refreshNetwork())
        XCTAssertFalse(driver.sharing)
        XCTAssertNotNil(driver.error)
        networks = [home]
        driver.refreshNetwork()
        XCTAssertEqual(driver.address, .loopback)
    }

    func testFullAccessStillNeedsScreenRecordingAndExplicitStart() {
        let networks = [home]
        let desktop = FakeDesktop()
        desktop.hasScreenPermission = false
        let driver = Driver(desktop: desktop, networkAddresses: { networks })
        driver.allowLocalNetwork(home)
        driver.setControl(true)
        driver.start()
        XCTAssertTrue(driver.needsScreenPermission)
        XCTAssertFalse(driver.sharing)
        XCTAssertNil(driver.code)
        XCTAssertFalse(driver.control)
        XCTAssertEqual(driver.address, .loopback)
    }
}
