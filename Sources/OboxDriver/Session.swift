import Foundation
import SystemConfiguration

struct Pairing {
    private(set) var code: String?
    private(set) var expires = Date.distantPast
    private var attempts = 0
    private var session: String?
    private var validUntil = Date.distantPast
    var paired: Bool { session != nil && validUntil > Date() }

    mutating func invite(now: Date = Date()) {
        guard !paired else { return }
        code = String(format: "%06d", Int.random(in: 0...999999))
        attempts = 5
        expires = now.addingTimeInterval(300)
    }

    mutating func redeem(_ value: String) -> String? {
        guard !paired, let code, Date() < expires, attempts > 0 else { return nil }
        attempts -= 1
        if attempts == 0 { self.code = nil }
        guard code == value else { return nil }
        self.code = nil
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
        session = token
        validUntil = Date().addingTimeInterval(12 * 3600)
        return token
    }

    func accepts(_ token: String?) -> Bool { paired && session == token }
}

protocol DesktopService: AnyObject {
    var canView: Bool { get }
    var canControl: Bool { get }
    func frame(_ completion: @escaping (Data?) -> Void)
    func send(_ input: DesktopInput) throws
}

extension Desktop: DesktopService {}

final class Session {
    private struct Pair: Decodable { let code: String }
    private struct Prompt: Decodable { let agent: String; let text: String }
    private struct State: Encodable {
        let host, workspace: String
        let desktopOnly: Bool
        let localModel: String?
        let agents: [String]
        let running, screen, control: Bool
        let messages: [ChatMessage]
    }

    let runner: AgentRunner
    let desktop: DesktopService
    private(set) var pairing = Pairing()
    var panelVisible: () -> Bool = { false }
    var shareScreen = false
    var allowControl = false
    var onChange: () -> Void = {}
    private var port: DesktopPort?
    private var snapshot: Data?
    private var capturing = false
    private let host = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"

    init(runner: AgentRunner, desktop: DesktopService) {
        self.runner = runner
        self.desktop = desktop
        runner.desktopServer = { [weak self] in self?.makeDesktopTools() }
    }

    var canView: Bool { shareScreen && !panelVisible() && desktop.canView }
    var canControl: Bool { allowControl && canView && desktop.canControl }

    func invite() {
        pairing.invite()
        onChange()
    }

    func revoke() {
        pairing = Pairing()
        detachTools()
        runner.clear()
        onChange()
    }

    func detachTools() {
        port = nil
        capturing = false
        snapshot = nil
    }

    private func makeDesktopTools() -> DesktopServer? {
        guard canControl, let path = Bundle.main.executablePath else { return nil }
        port = DesktopPort { [weak self] payload in
            guard let self, self.pairing.paired, self.runner.running, self.canControl,
                  payload.count <= 16384,
                  let input = try? JSONDecoder().decode(DesktopInput.self, from: payload) else { return nil }
            if input.type == "screenshot" {
                if let frame = self.snapshot { self.snapshot = nil; return frame }
                if !self.capturing {
                    self.capturing = true
                    self.desktop.frame { [weak self, weak port = self.port] frame in
                        guard let self, let port, port === self.port else { return }
                        self.capturing = false
                        self.snapshot = frame
                    }
                }
                return Data([0])
            }
            do { try self.desktop.send(input); return Data([1]) }
            catch { return nil }
        }
        guard let port else { return nil }
        return DesktopServer(command: path, arguments: ["--desktop-tools"], environment: ["OBOX_PORT": port.name])
    }

    private static let assets: [String: Response] = {
        var result = [String: Response]()
        let files = ["index.html": "text/html; charset=utf-8", "app.js": "text/javascript; charset=utf-8",
                     "app.css": "text/css; charset=utf-8", "obox.png": "image/png"]
        for (file, type) in files {
            let appResource = Bundle.main.url(forResource: file, withExtension: nil, subdirectory: "Web")
            guard let url = appResource ?? Bundle.module.url(forResource: file, withExtension: nil, subdirectory: "Web"),
                  let data = try? Data(contentsOf: url) else { continue }
            result[file == "index.html" ? "/" : "/" + file] = Response(status: 200, type: type, data: data)
        }
        return result
    }()

    func handle(_ req: Request, send: @escaping (Response) -> Void) {
        if req.method == "GET", let page = Self.assets[req.path] { return send(page) }
        if req.path == "/favicon.ico" { return send(Response(status: 204, type: "image/x-icon", data: Data())) }
        var ok = Response.json([String: String]())
        let decoder = JSONDecoder()
        if req.method == "POST", req.path == "/api/pair" {
            guard let body = try? decoder.decode(Pair.self, from: req.body),
                  let token = pairing.redeem(body.code) else {
                onChange()
                return send(.error(403, "Check the code or request a new one on the Mac."))
            }
            ok.cookie = token
            onChange()
            return send(ok)
        }
        guard pairing.accepts(req.token) else { return send(.error(401, "Pair this browser on the Mac.")) }
        do {
            switch (req.method, req.path) {
            case ("GET", "/api/state"):
                let state = State(host: host, workspace: runner.workspace.lastPathComponent,
                                  desktopOnly: runner.mode == .desktop, localModel: runner.mode.model,
                                  agents: runner.available, running: runner.running,
                                  screen: canView, control: canControl, messages: runner.messages)
                return send(.json(state))
            case ("GET", "/api/frame"):
                guard canView else { return send(.error(403, "Enable screen sharing on the Mac.")) }
                return desktop.frame { [weak self] frame in
                    guard let self, self.pairing.accepts(req.token), self.canView, let frame else {
                        return send(.error(503, "Screen unavailable."))
                    }
                    send(Response(status: 200, type: "image/jpeg", data: frame))
                }
            case ("POST", "/api/input"):
                guard canControl else { return send(.error(403, "Enable control on the Mac.")) }
                guard !runner.running else { return send(.error(409, "Stop the task before taking control.")) }
                try desktop.send(decoder.decode(DesktopInput.self, from: req.body))
            case ("POST", "/api/chat"):
                guard !runner.running else { return send(.error(409, "An agent is already working.")) }
                let prompt = try decoder.decode(Prompt.self, from: req.body)
                detachTools()
                try runner.start(agent: prompt.agent, text: prompt.text)
            case ("POST", "/api/stop"):
                detachTools()
                runner.stop()
            case ("POST", "/api/clear"):
                detachTools()
                runner.clear()
            case ("POST", "/api/logout"):
                revoke()
                ok.cookie = ""
            default:
                return send(.error(404, "Unknown route."))
            }
            send(ok)
        } catch is DecodingError { send(.error(400, "Invalid request.")) }
        catch { send(.error(400, error.localizedDescription)) }
    }
}
