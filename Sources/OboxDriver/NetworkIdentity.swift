import CryptoKit
import Foundation
import Network
import Security
import Darwin

/// Only Wi-Fi / Ethernet interfaces with a private or shared IPv4 address are offered.
/// The listener also checks the peer's subnet, even when the Mac has other routes.
struct LocalAddress: Equatable, Codable {
    let ip: String
    let mask: UInt32
    let interfaceName: String?

    init(ip: String, mask: UInt32, interfaceName: String? = nil) {
        self.ip = ip
        self.mask = mask
        self.interfaceName = interfaceName
    }

    static let loopback = LocalAddress(ip: "127.0.0.1", mask: 0xff000000)

    var browserName: String { self == .loopback ? "localhost" : LocalAlias.hostname }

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
            let interface = String(cString: value.ifa_name)
            guard interface.hasPrefix("en"),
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
                results.append(LocalAddress(ip: ip, mask: bits, interfaceName: interface))
            }
        }
        return results
    }
}

struct DriverError: LocalizedError {
    let errorDescription: String?
    init(_ reason: String) { errorDescription = reason }
}

/// Keep a single active, self-signed certificate. Never modify the user's keychain.
struct NetworkIdentity {
    let identity: SecIdentity
    let fingerprint: String
    private static let lock = NSLock()

    static func load(directory: URL, address: LocalAddress = .loopback) throws -> Self {
        guard IPv4Address(address.ip) != nil, address.ip.allSatisfy({ "0123456789.".contains($0) }) else {
            throw DriverError("Choose a valid local IPv4 address.")
        }
        // A cancelled Start can overlap a second Start on a different network.
        lock.lock()
        defer { lock.unlock() }
        let files = try PrivateDirectory(directory)
        let san = "IP:\(address.ip),DNS:\(address.browserName)"
        let names = Data(san.utf8)
        let scope = try files.read("names")
        let cert = try files.read("host.der", maxAge: 360 * 86400)
        let key = try files.read("host.key")
        if scope == names, let cert, let key {
            return try make(certData: cert, keyData: key)
        }

        // Cover just the selected IP and the fixed browser name. Replace the previous pair instead
        // of keeping a history of the Mac's addresses or accumulating keys.
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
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
        let certData = try Data(contentsOf: tmp.appendingPathComponent("host.der"))
        let keyData = try Data(contentsOf: tmp.appendingPathComponent("host.key"))
        let result = try make(certData: certData, keyData: keyData)
        // Commit the scope last. A partial rotation is retried on the next load.
        try files.write(Data(), to: "names")
        try files.write(keyData, to: "host.key")
        try files.write(certData, to: "host.der")
        try files.write(names, to: "names")
        return result
    }

    private static func make(certData: Data, keyData: Data) throws -> Self {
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

/// Pin the directory with a descriptor. Never follow a link or change permissions
/// through a path that could have been replaced since it was checked.
final class PrivateDirectory {
    private let fd: Int32
    private static let unsafe = DriverError("Check the ownership and permissions of Open Box’s application data.")

    init(_ url: URL) throws {
        let parent = url.deletingLastPathComponent()
        let name = url.lastPathComponent
        guard url.isFileURL, !["", ".", "..", "/"].contains(name) else { throw Self.unsafe }
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        let base = open(parent.path, flags)
        guard base >= 0 else { throw Self.unsafe }
        defer { close(base) }
        guard mkdirat(base, name, 0o700) == 0 || errno == EEXIST else { throw Self.unsafe }
        let directory = openat(base, name, flags)
        guard directory >= 0 else { throw Self.unsafe }
        var info = stat()
        guard fstat(directory, &info) == 0, info.st_uid == getuid(), fchmod(directory, 0o700) == 0 else {
            close(directory)
            throw Self.unsafe
        }
        fd = directory
    }

    deinit { close(fd) }

    func read(_ name: String, maxAge: TimeInterval? = nil) throws -> Data? {
        let file = openat(fd, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard file >= 0 else {
            if errno == ENOENT { return nil }
            throw Self.unsafe
        }
        defer { close(file) }
        var info = stat()
        guard fstat(file, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_nlink == 1, info.st_size <= 65536,
              fchmod(file, 0o600) == 0 else { throw Self.unsafe }
        if let maxAge {
            let age = Date().timeIntervalSince1970 - TimeInterval(info.st_mtimespec.tv_sec)
            guard (0...maxAge).contains(age) else { return nil }
        }
        return try FileHandle(fileDescriptor: file, closeOnDealloc: false).readToEnd()
    }

    func write(_ data: Data, to name: String) throws {
        let temporary = UUID().uuidString
        let file = openat(fd, temporary, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Self.unsafe }
        defer { close(file); unlinkat(fd, temporary, 0) }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: false)
        try handle.write(contentsOf: data)
        guard renameat(fd, temporary, fd, name) == 0 else { throw Self.unsafe }
    }
}
