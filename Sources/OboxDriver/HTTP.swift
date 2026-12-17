import Foundation
import Network
import Security

struct Request {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
    // Populated from NWConnection, never from a forwarded HTTP header.
    var peer = "127.0.0.1"

    // One request per connection. No chunked bodies, proxy headers or pipelining.
    static func parse(_ data: Data) throws -> Request? {
        let invalid = DriverError("Malformed request")
        guard data.count <= 8192 + 65536 else { throw invalid }
        guard let boundary = data.range(of: Data("\r\n\r\n".utf8)) else {
            if data.count > 8192 { throw invalid }
            return nil
        }
        guard boundary.upperBound <= 8192,
              let header = String(data: data[..<boundary.lowerBound], encoding: .utf8) else { throw invalid }
        let lines = header.components(separatedBy: "\r\n")
        guard lines.allSatisfy({ $0.utf8.allSatisfy { (32...126).contains($0) } }) else { throw invalid }
        let start = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard start.count == 3, start[2] == "HTTP/1.1", ["GET", "POST"].contains(start[0]),
              start[1].first == "/" else { throw invalid }
        var headers = [String: String]()
        for line in lines.dropFirst() {
            guard let split = line.firstIndex(of: ":") else { throw invalid }
            let key = line[..<split].lowercased()
            guard !key.isEmpty, key.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }), headers[key] == nil else { throw invalid }
            headers[key] = line[line.index(after: split)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil, headers["expect"] == nil,
              headers["content-length"]?.allSatisfy({ $0.isNumber }) != false,
              let count = Int(headers["content-length"] ?? "0"), (0...65536).contains(count),
              start[0] != "GET" || count == 0 else { throw invalid }
        let body = data[boundary.upperBound...]
        if body.count < count { return nil }
        guard body.count == count else { throw invalid }
        return Request(method: String(start[0]), path: String(start[1]), headers: headers, body: Data(body))
    }

    func isAllowed(hosts: Set<String>) -> Bool {
        guard let host = headers["host"]?.lowercased(), hosts.contains(host) else { return false }
        if let site = headers["sec-fetch-site"], site != "none", site != "same-origin" { return false }
        if let origin = headers["origin"], origin.lowercased() != "https://" + host { return false }
        if path.hasPrefix("/api/"), headers["x-obox"] != "1" { return false }
        if method == "POST" {
            return headers["origin"] != nil && headers["x-obox"] == "1" &&
                headers["content-type"]?.lowercased().components(separatedBy: ";").first == "application/json"
        }
        return true
    }

    var token: String? {
        let prefix = "__Host-obox="
        for pair in (headers["cookie"] ?? "").components(separatedBy: ";") {
            let value = pair.trimmingCharacters(in: .whitespaces)
            if value.hasPrefix(prefix) { return String(value.dropFirst(prefix.count)) }
        }
        return nil
    }
}

struct Response {
    let status: Int
    let type: String
    let data: Data
    var cookie: String?
    var pointer: PointerFrame?

    static func json<T: Encodable>(_ value: T, status: Int = 200) -> Response {
        Response(status: status, type: "application/json", data: (try? JSONEncoder().encode(value)) ?? Data())
    }

    static func error(_ code: Int, _ message: String) -> Response {
        json(["error": message], status: code)
    }

    var bytes: Data {
        let reason = [200:"OK", 202:"Accepted", 204:"No Content", 400:"Bad Request", 401:"Unauthorized",
                      403:"Forbidden", 404:"Not Found", 409:"Conflict", 429:"Too Many Requests",
                      503:"Unavailable"][status] ?? "Error"
        var lines = ["HTTP/1.1 \(status) \(reason)", "Content-Type: \(type)", "Content-Length: \(data.count)",
                     "Cache-Control: no-store", "Referrer-Policy: same-origin", "X-Content-Type-Options: nosniff",
                     "Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; img-src 'self' blob:; frame-ancestors 'none'; base-uri 'none'; form-action 'self'; object-src 'none'",
                     "Cross-Origin-Opener-Policy: same-origin",
                     "Permissions-Policy: camera=(), microphone=(), geolocation=(), display-capture=()",
                     "Cross-Origin-Resource-Policy: same-origin", "X-Frame-Options: DENY", "Connection: close"]
        if status == 200, type == "image/jpeg", let pointer, let metadata = try? JSONEncoder().encode(pointer) {
            lines.append("X-Obox-Pointer: \(metadata.base64EncodedString())")
        }
        if let cookie { lines.append("Set-Cookie: __Host-obox=\(cookie); Secure; HttpOnly; SameSite=Strict; Path=/" + (cookie.isEmpty ? "; Max-Age=0" : "")) }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8) + data
    }
}

/// Always accept the numeric host. Only allow the LAN name after Bonjour
/// has successfully claimed it on the interface the user chose.
struct BrowserAddress: Equatable {
    let address: LocalAddress
    let port: UInt16
    var aliasActive = false

    var numeric: String { "\(address.ip):\(port)" }
    var named: String { "\(address.browserName):\(port)" }
    var preferred: String { address == .loopback || aliasActive ? named : numeric }
    var hosts: Set<String> { [numeric, preferred] }
}

final class LocalServer {
    typealias Handler = (Request, @escaping (Response) -> Void) -> Void
    private let listener: NWListener
    private let address: LocalAddress
    private let handler: Handler
    private var active = [ObjectIdentifier: NWConnection]()
    private let alias = LocalAlias()
    private(set) var browserAddress: BrowserAddress
    private var closed = false

    init(address: LocalAddress, port: UInt16, identity: NetworkIdentity, handler: @escaping Handler) throws {
        self.address = address
        self.handler = handler
        let tls = NWProtocolTLS.Options()
        guard let id = sec_identity_create(identity.identity), let endpointPort = NWEndpoint.Port(rawValue: port) else {
            throw DriverError("Failed to configure HTTPS.")
        }
        sec_protocol_options_set_local_identity(tls.securityProtocolOptions, id)
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let params = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        params.requiredLocalEndpoint = .hostPort(host: .init(address.ip), port: endpointPort)
        listener = try NWListener(using: params)
        browserAddress = BrowserAddress(address: address, port: port)
    }

    func advertise(_ changed: @escaping (BrowserAddress) -> Void) {
        guard !closed, address != .loopback else { return }
        alias.start(address: address) { [weak self] available in
            guard let self, !self.closed, self.browserAddress.aliasActive != available else { return }
            self.browserAddress.aliasActive = available
            changed(self.browserAddress)
        }
    }

    func start(ready: @escaping () -> Void, failure: @escaping (String) -> Void) {
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, !self.closed else { return }
            switch state {
            case .ready: ready()
            case .failed(let error), .waiting(let error): failure(error.localizedDescription)
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] conn in
            guard let self, !self.closed, self.active.count < 24,
                  case .hostPort(.ipv4(let ip), _) = conn.endpoint,
                  self.address.allows("\(ip)") else { conn.cancel(); return }
            let key = ObjectIdentifier(conn)
            self.active[key] = conn
            conn.stateUpdateHandler = { [weak self, weak conn] state in
                switch state {
                case .cancelled, .failed:
                    if case .failed = state { conn?.cancel() }
                    if self?.active[key] === conn { self?.active.removeValue(forKey: key) }
                default: break
                }
            }
            conn.start(queue: .main)
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak conn] in conn?.cancel() }
            self.receive(conn, Data(), peer: "\(ip)")
        }
        listener.start(queue: .main)
    }

    private func receive(_ conn: NWConnection, _ partial: Data, peer: String) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak conn] data, _, finished, error in
            guard let self, !self.closed, let conn, let data, !data.isEmpty, error == nil else {
                conn?.cancel()
                return
            }
            func send(_ response: Response) {
                // A queued write is not a delivered JPEG. Finish the TLS stream,
                // then wait for the peer to close (bounded by the connection timer).
                conn.send(content: response.bytes, contentContext: .finalMessage, isComplete: true,
                          completion: .contentProcessed { error in
                    guard error == nil, !finished else { conn.cancel(); return }
                    conn.receive(minimumIncompleteLength: 1, maximumLength: 1) { _, _, _, _ in
                        conn.cancel()
                    }
                })
            }
            do {
                let buffer = partial + data
                guard var request = try Request.parse(buffer) else {
                    if finished { conn.cancel() } else { self.receive(conn, buffer, peer: peer) }
                    return
                }
                guard request.isAllowed(hosts: self.browserAddress.hosts) else { return send(.error(403, "Invalid origin.")) }
                if self.address.interfaceName != nil, !LocalAddress.available().contains(self.address) {
                    return send(.error(403, "Network changed."))
                }
                request.peer = peer
                self.handler(request, send)
            } catch { send(.error(400, "Invalid request.")) }
        }
    }

    func stop() {
        closed = true
        alias.stop()
        listener.cancel()
        for connection in active.values { connection.cancel() }
        active.removeAll()
    }
}
