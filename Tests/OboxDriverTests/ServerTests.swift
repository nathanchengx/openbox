import Foundation
import XCTest
@testable import OboxDriver

final class ServerTests: XCTestCase {
    func testHTTPSAndPackagedWebAssets() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let cert = try NetworkIdentity.load(directory: directory)
        XCTAssertEqual(try NetworkIdentity.load(directory: directory).fingerprint, cert.fingerprint)
        let der = try Data(contentsOf: directory.appendingPathComponent("host.der"))
        let pem = directory.appendingPathComponent("test.pem")
        let trusted = "-----BEGIN CERTIFICATE-----\n" + der.base64EncodedString(options: .lineLength64Characters)
            + "\n-----END CERTIFICATE-----\n"
        try Data(trusted.utf8).write(to: pem)
        let session = Session(runner: AgentRunner(workspace: directory, searchPaths: []), desktop: FakeDesktop())
        let port = UInt16.random(in: 20000...40000)
        let server = try LocalServer(address: .loopback, port: port, identity: cert, handler: session.handle)
        defer { server.stop() }
        let finished = expectation(description: "TLS response")
        server.start(ready: {
            DispatchQueue.global().async {
                defer { finished.fulfill() }
                do {
                    for (name, resource, marker) in [
                        ("localhost", "/", "Pair your browser"), ("127.0.0.1", "/", "Pair your browser"),
                        ("localhost", "/app.js", "api/"), ("localhost", "/app.css", ".pairing"),
                        ("localhost", "/api/state", "Pair this browser")
                    ] {
                        let request = Process()
                        request.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
                        request.arguments = ["-q", "--noproxy", "*", "--ipv4", "--cacert", pem.path, "-H", "X-Obox: 1", "--max-time", "5", "--silent", "--show-error",
                                             "https://\(name):\(port)" + resource]
                        let pipe = Pipe()
                        request.standardOutput = pipe
                        try request.run()
                        let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                        request.waitUntilExit()
                        XCTAssertEqual(request.terminationStatus, 0)
                        XCTAssertTrue(text.contains(marker), "Resource missing: \(resource)")
                    }
                } catch { XCTFail(error.localizedDescription) }
            }
        }, failure: { reason in XCTFail(reason); finished.fulfill() })
        wait(for: [finished], timeout: 25)
    }
}
