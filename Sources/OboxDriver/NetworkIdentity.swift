import CryptoKit
import Foundation
import Network
import Security
import SystemConfiguration

/// Only Wi-Fi / Ethernet interfaces with a private or shared IPv4 address are offered.
/// The listener also checks the peer's subnet, even when the Mac has other routes.
struct LocalAddress: Equatable {
    let ip: String
    let mask: UInt32
    static let loopback = LocalAddress(ip: "127.0.0.1", mask: 0xff000000)

    private static func number(_ ip: String) -> UInt32 {
        inet_addr(ip).bigEndian
    }

    func allows(_ other: String) -> Bool {
        guard IPv4Address(other) != nil, mask != 0 else { return false }
        let n = Self.number(other)
        let local = Self.number(ip)
        guard (n & mask) == (local & mask) else { return false }
        if self == .loopback { return n >> 24 == 127 }
        return Self.isPrivate(n) && Self.isShared(n) == usesSharedRange
    }

    // Some Wi-Fi and Ethernet networks use RFC 6598 shared address space.
    var usesSharedRange: Bool { Self.isShared(Self.number(ip)) }

    private static func isShared(_ n: UInt32) -> Bool { n >> 22 == 0x191 }

    private static func isPrivate(_ n: UInt32) -> Bool {
        isShared(n) || n >> 24 == 10 || n >> 20 == 0xac1 || n >> 16 == 0xc0a8 || n >> 16 == 0xa9fe
    }

    static func available() -> [LocalAddress] {
        var head: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&head) == 0, let first = head else { return [] }
        defer { freeifaddrs(head) }
        var results = [LocalAddress]()
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let value = ptr.pointee
            guard String(cString: value.ifa_name).hasPrefix("en"),
                  value.ifa_flags & UInt32(IFF_UP | IFF_RUNNING) == UInt32(IFF_UP | IFF_RUNNING),
                  let addr = value.ifa_addr, addr.pointee.sa_family == AF_INET,
                  let mask = value.ifa_netmask else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let ip = String(cString: host)
            let bits = mask.withMemoryRebound(to: sockaddr_in.self, capacity: 1) {
                $0.pointee.sin_addr.s_addr.bigEndian
            }
            if isPrivate(number(ip)), bits != 0 {
                results.append(LocalAddress(ip: ip, mask: bits))
            }
        }
        return results
    }

    static var hostname: String? {
        guard let label = SCDynamicStoreCopyLocalHostName(nil) as String?,
              label.range(of: "^[A-Za-z0-9-]+$", options: .regularExpression) != nil else { return nil }
        return label.lowercased() + ".local"
    }
}

struct DriverError: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

/// One self-signed identity per installation. Never trust or modify a user's keychain.
struct NetworkIdentity {
    let identity: SecIdentity
    let fingerprint: String

    static func load(directory: URL) throws -> Self {
        let fm = FileManager.default
        try fm.createDirectory(at: directory, withIntermediateDirectories: true,
                               attributes: [.posixPermissions: 0o700])
        let keyFile = directory.appendingPathComponent("host.key")
        let certFile = directory.appendingPathComponent("host.der")
        let hosts = (LocalAddress.available().map { $0.ip }.sorted() + ["127.0.0.1"]).map { "IP:" + $0 }
        let dns = LocalAddress.hostname.map { ["DNS:" + $0] } ?? []
        let san = (hosts + dns + ["DNS:localhost"]).joined(separator: ",")
        let namesFile = directory.appendingPathComponent("names")
        let created = (try? certFile.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let age = -(created ?? .distantPast).timeIntervalSinceNow
        if (try? String(contentsOf: namesFile, encoding: .utf8)) != san || age > 360 * 86400
            || !fm.fileExists(atPath: keyFile.path) {
            let tmp = directory.appendingPathComponent(UUID().uuidString)
            try fm.createDirectory(at: tmp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            defer { try? fm.removeItem(at: tmp) }
            func openssl(_ args: [String]) throws {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
                p.currentDirectoryURL = tmp
                p.arguments = args
                p.standardError = FileHandle.nullDevice
                p.environment = ["PATH": "/usr/bin:/bin"]
                try p.run()
                p.waitUntilExit()
                guard p.terminationStatus == 0 else { throw DriverError("Could not create this Mac’s HTTPS certificate.") }
            }
            try openssl(["req", "-x509", "-nodes", "-newkey", "rsa:2048", "-sha256", "-days", "365",
                         "-subj", "/CN=Open Box Driver", "-keyout", "private.pem", "-outform", "DER",
                         "-out", "host.der", "-addext", "subjectAltName=" + san,
                         "-addext", "extendedKeyUsage=serverAuth"])
            try openssl(["rsa", "-in", "private.pem", "-outform", "DER", "-out", "host.key"])
            try Data(contentsOf: tmp.appendingPathComponent("host.key")).write(to: keyFile, options: .atomic)
            try fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: keyFile.path)
            try Data(contentsOf: tmp.appendingPathComponent("host.der")).write(to: certFile, options: .atomic)
            try san.write(to: namesFile, atomically: true, encoding: .utf8)
        }
        let certData = try Data(contentsOf: certFile)
        let keyData = try Data(contentsOf: keyFile)
        let attrs = [kSecAttrKeyType: kSecAttrKeyTypeRSA, kSecAttrKeyClass: kSecAttrKeyClassPrivate] as CFDictionary
        guard let cert = SecCertificateCreateWithData(nil, certData as CFData),
              let key = SecKeyCreateWithData(keyData as CFData, attrs, nil),
              let identity = SecIdentityCreate(nil, cert, key) else {
            throw DriverError("Failed to load the local certificate. Reset the identity folder and retry.")
        }
        let fingerprint = SHA256.hash(data: certData).map { String(format: "%02X", $0) }.joined(separator: ":")
        return Self(identity: identity, fingerprint: fingerprint)
    }
}
