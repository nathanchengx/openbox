import Foundation
import XCTest
@testable import OboxDriver

final class IdentityTests: XCTestCase {
    private let fm = FileManager.default
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var folder: URL { root.appendingPathComponent("Identity", isDirectory: true) }

    override func tearDownWithError() throws {
        if fm.fileExists(atPath: root.path) { try fm.removeItem(at: root) }
    }

    private func permissions(_ item: URL) throws -> Int {
        let attributes = try fm.attributesOfItem(atPath: item.path)
        return try XCTUnwrap(attributes[.posixPermissions] as? Int)
    }

    func testNetworkSelectionIncludesInterface() {
        let address = LocalAddress(ip: "192.168.1.24", mask: 0xffffff00, interfaceName: "en0")
        let other = LocalAddress(ip: address.ip, mask: address.mask, interfaceName: "en1")
        XCTAssertNotEqual(address, other)
        XCTAssertTrue(address.allows("192.168.1.3"))
    }

    func testCertificateIsScopedAndOnlyOneIdentityIsRetained() throws {
        let local = try NetworkIdentity.load(directory: folder)
        let cert = folder.appendingPathComponent("host.der")
        // The DER subjectAltName sequence must contain exactly these entries.
        let loopbackSAN = Data([0x30, 17, 0x87, 4, 127, 0, 0, 1, 0x82, 9]) + Data("localhost".utf8)
        XCTAssertNotNil(try Data(contentsOf: cert).range(of: loopbackSAN))
        let selected = LocalAddress(ip: "192.168.1.24", mask: 0xffffff00, interfaceName: "en0")
        let lan = try NetworkIdentity.load(directory: folder, address: selected)
        XCTAssertNotEqual(local.fingerprint, lan.fingerprint)
        let lanSAN = Data([0x30, 18, 0x87, 4, 192, 168, 1, 24, 0x82, 10]) + Data("obox.local".utf8)
        XCTAssertNotNil(try Data(contentsOf: cert).range(of: lanSAN))
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: folder.path).sorted(), ["host.der", "host.key", "names"])

        let key = folder.appendingPathComponent("host.key")
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: key.path)
        XCTAssertEqual(try NetworkIdentity.load(directory: folder, address: selected).fingerprint, lan.fingerprint)
        XCTAssertEqual(try permissions(folder), 0o700)
        for file in ["host.der", "host.key", "names"] {
            XCTAssertEqual(try permissions(folder.appendingPathComponent(file)), 0o600)
        }
    }

    func testRefusesLinkedIdentityDirectory() throws {
        let outside = root.appendingPathComponent("Other", isDirectory: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        let mode = try permissions(outside)
        try fm.createSymbolicLink(at: folder, withDestinationURL: outside)
        XCTAssertThrowsError(try NetworkIdentity.load(directory: folder))
        XCTAssertEqual(try permissions(outside), mode)
        XCTAssertTrue(try fm.contentsOfDirectory(atPath: outside.path).isEmpty)
    }

    func testRefusesLinkedIdentityFilesWithoutTouchingTarget() throws {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        let outside = root.appendingPathComponent("Other")
        let contents = Data("Unrelated file".utf8)
        try contents.write(to: outside)
        try fm.setAttributes([.posixPermissions: 0o644], ofItemAtPath: outside.path)
        for name in ["host.key", "host.der", "names"] {
            let link = folder.appendingPathComponent(name)
            try fm.createSymbolicLink(at: link, withDestinationURL: outside)
            XCTAssertThrowsError(try NetworkIdentity.load(directory: folder))
            try fm.removeItem(at: link)
            try fm.linkItem(at: outside, to: link)
            XCTAssertThrowsError(try NetworkIdentity.load(directory: folder))
            try fm.removeItem(at: link)
        }
        XCTAssertEqual(try Data(contentsOf: outside), contents)
        XCTAssertEqual(try permissions(outside), 0o644)
    }
}
