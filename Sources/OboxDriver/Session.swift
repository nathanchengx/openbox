import Foundation
import SystemConfiguration

struct Pairing {
    struct Pending: Equatable {
        let id = UUID()
        let peer: String
        let digits = String(format: "%04d", Int.random(in: 0...9999))
        fileprivate let request = Pairing.secret()
        fileprivate(set) var approved = false
    }

    private(set) var code: String?
    private(set) var pending: Pending?
    private(set) var expires = Date.distantPast
    private var attempts = 0
    private var session: String?
    private var browser: String?
    private var deadline = Date.distantPast
    var paired: Bool { session != nil && expires > Date() }
    var expired: Bool { Date() >= expires }

    private static func secret() -> String {
        (0..<32).map { _ in String(format: "%02x", UInt8.random(in: .min ... .max)) }.joined()
    }

    mutating func invite(now: Date = Date()) {
        guard session == nil, pending == nil else { return }
        code = String(format: "%06d", Int.random(in: 0...999999))
        attempts = 5
        expires = now.addingTimeInterval(300)
    }

    // A correct PIN only allows a browser to request approval.
    mutating func begin(_ value: String, peer: String, now: Date = Date()) -> Pending? {
        guard let code, now < expires, attempts > 0 else { return nil }
        attempts -= 1
        guard code == value else {
            if attempts == 0 { self = Pairing() }
            return nil
        }
        self.code = nil
        pending = Pending(peer: peer)
        expires = now.addingTimeInterval(60)
        return pending
    }

    mutating func approve(_ id: UUID, now: Date = Date()) -> Bool {
        guard now < expires, pending?.id == id, pending?.approved == false else { return false }
        pending?.approved = true
        return true
    }

    func waiting(for request: String, peer: String, now: Date = Date()) -> Bool {
        now < expires && pending?.peer == peer && pending?.request == request
    }

    mutating func finish(_ request: String, peer: String, now: Date = Date()) -> String? {
        guard waiting(for: request, peer: peer, now: now), pending?.approved == true else { return nil }
        pending = nil
        session = Self.secret()
        browser = peer
        deadline = now.addingTimeInterval(8 * 3600)
        expires = now.addingTimeInterval(900)
        return session
    }

    func accepts(_ token: String?, peer: String, now: Date = Date()) -> Bool {
        now < expires && browser == peer && session != nil && session == token
    }

    mutating func authenticate(_ token: String?, peer: String, now: Date = Date()) -> Bool {
        guard accepts(token, peer: peer, now: now) else { return false }
        // A connected browser polls for state, even while simply watching the screen.
        expires = min(deadline, now.addingTimeInterval(900))
        return true
    }
}

protocol DesktopService: AnyObject {
    var hasScreenPermission: Bool { get }
    var hasControlPermission: Bool { get }
    var accessibilityApproved: Bool { get }
    func invalidateFrames()
    func requestView()
    func requestControl()
    var canView: Bool { get }
    var canControl: Bool { get }
    var pointer: PointerPosition? { get }
    func frame(_ completion: @escaping (Data?) -> Void)
    func send(_ input: DesktopInput) throws
}

extension DesktopService {
    var accessibilityApproved: Bool { hasControlPermission }
    var pointer: PointerPosition? { nil }
    func invalidateFrames() {}
}
extension Desktop: DesktopService {}

final class Session {
    private struct Pair: Decodable { let code: String }
    private struct Approval: Decodable { let request: String; let cancel: Bool? }
    private struct Prompt: Decodable { let agent: String?; let text: String }
    private struct Removal: Decodable { let id: UUID }
    private struct State: Encodable {
        let host: String
        let defaultAgent: String?
        let desktopOnly: Bool
        let localModel: String?
        let agents: [String]
        let running, screen, driverOpen, controlPermission, controlPending, inputEnabled, control: Bool
        let messages: [ChatMessage]
        let queued: [QueuedMessage]
    }

    let runner: AgentRunner
    let desktop: DesktopService
    private(set) var pairing = Pairing()
    private(set) var browserHost: String?
    var panelVisible: () -> Bool = { false }
    var controlPending: () -> Bool = { false }
    var allowControl = false {
        didSet {
            if !allowControl {
                pointerHistory.clear()
                runner.revokeQueuedControl()
            }
        }
    }
    private var pointerHistory = PointerHistory()
    var onChange: () -> Void = {}
    private var port: DesktopPort?
    var launch: (MacLaunch, @escaping (Bool) -> Void) -> Void = { $0.open(completion: $1) }
    private var launchResult: Data?
    private var launchID = UUID()
    private var snapshot: Data?
    private var capturing = false
    private var frameGeneration = 0
    private let host = SCDynamicStoreCopyComputerName(nil, nil) as String? ?? "Mac"

    init(runner: AgentRunner, desktop: DesktopService) {
        self.runner = runner
        self.desktop = desktop
        runner.onDesktopEnd = { [weak self] in self?.detachTools() }
        runner.canContinue = { [weak self] in
            guard let self else { return false }
            return self.pairing.paired && self.canView
        }
        runner.presentFile = { [weak self] file, done in
            guard let self, self.port != nil, self.pairing.paired, self.canControl else { done(false); return }
            self.launch(.preview(file), done)
        }
        runner.desktopServer = { [weak self] in self?.makeDesktopTools() }
    }

    var canView: Bool { desktop.canView }
    var canControl: Bool { allowControl && !panelVisible() && canView && desktop.canControl }

    func invite() {
        guard desktop.canView else { revoke(); return }
        pairing.invite()
        onChange()
    }

    func approve(_ id: UUID) {
        guard desktop.canView, !pairing.expired else { revoke(); return }
        if pairing.approve(id) { onChange() }
    }

    func pauseDesktop() {
        frameGeneration &+= 1
        pointerHistory.clear()
        snapshot = nil
        capturing = false
        desktop.invalidateFrames()
    }

    func revoke() {
        allowControl = false
        pairing = Pairing()
        browserHost = nil
        pauseDesktop()
        detachTools()
        runner.clear()
        onChange()
    }

    func detachTools() {
        port = nil
        launchResult = nil
        capturing = false
        snapshot = nil
    }

    private func sendInput(_ input: DesktopInput, agent: Bool) throws {
        try desktop.send(input)
        pointerHistory.record(input, agent: agent)
    }

    private func makeDesktopTools() -> DesktopServer? {
        guard canControl, let path = Bundle.main.executablePath else { return nil }
        port = DesktopPort { [weak self] payload in
            guard let self, self.pairing.paired, self.runner.running, self.canControl,
                  payload.count <= 16384,
                  let input = try? JSONDecoder().decode(DesktopInput.self, from: payload) else { return nil }
            // The MCP helper serializes requests. Poll for the asynchronous
            // Launch Services result without opening the app a second time.
            if input.type == "launch_status" { return self.launchResult }
            if let target = MacLaunch(input) {
                let id = UUID()
                self.launchID = id
                self.launchResult = Data([0])
                self.launch(target) { [weak self, weak port = self.port] success in
                    guard let self, let port, self.port === port, self.launchID == id else { return }
                    if success, case .preview(let file) = target { self.runner.displayedFile = file }
                    self.launchResult = Data([success ? 1 : 2])
                }
                return self.launchResult
            }
            if input.type == "screenshot" {
                if let frame = self.snapshot { self.snapshot = nil; return frame }
                if !self.capturing {
                    self.capturing = true
                    let generation = self.frameGeneration
                    self.desktop.frame { [weak self, weak port = self.port] frame in
                        guard let self, let port, port === self.port, self.frameGeneration == generation else { return }
                        self.capturing = false
                        if self.pairing.paired && self.runner.running && self.canControl {
                            self.snapshot = frame
                        }
                    }
                }
                return Data([0])
            }
            do { try self.sendInput(input, agent: true); return Data([1]) }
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
        let isPairing = req.method == "POST" && req.path == "/api/pair"
        let isApproval = req.method == "POST" && req.path == "/api/approval"
        let denied = Response.error(401, "Pair this browser on the Mac.")
        // Keep approval and the session on the same validated HTTPS origin.
        let authority = req.headers["host"]?.lowercased() ?? ""
        if let browserHost, browserHost != authority { return send(denied) }
        if !isPairing && !isApproval {
            guard pairing.authenticate(req.token, peer: req.peer) else {
                if pairing.expired { revoke() }
                return send(denied)
            }
            if req.method == "POST", req.path == "/api/logout" {
                revoke()
                ok.cookie = ""
                return send(ok)
            }
        }
        // Never rely on the menu bar's periodic lock/permission checks alone.
        guard desktop.canView else {
            revoke()
            return send(isPairing || isApproval ? .error(403, "Unlock the Mac and start sharing again.") : denied)
        }
        if isPairing {
            guard let body = try? decoder.decode(Pair.self, from: req.body),
                  let pending = pairing.begin(body.code, peer: req.peer) else {
                if pairing.expired { revoke() }
                return send(.error(403, "Check the code or start sharing again on the Mac."))
            }
            browserHost = authority
            onChange()
            return send(.json(["approval": pending.digits, "request": pending.request], status: 202))
        }
        if isApproval {
            guard let body = try? decoder.decode(Approval.self, from: req.body),
                  pairing.waiting(for: body.request, peer: req.peer), let pending = pairing.pending else {
                if pairing.expired { revoke() }
                return send(.error(403, "Start sharing again on the Mac."))
            }
            if body.cancel == true {
                revoke()
            } else if let token = pairing.finish(body.request, peer: req.peer) {
                ok.cookie = token
                onChange()
            } else {
                return send(.json(["approval": pending.digits], status: 202))
            }
            return send(ok)
        }
        // The host can lose Accessibility between the Driver's permission polls.
        if !pointerHistory.isEmpty && !canControl { pointerHistory.clear() }
        do {
            switch (req.method, req.path) {
            case ("GET", "/api/state"):
                let state = State(host: host, defaultAgent: runner.mode.defaultAgent,
                                  desktopOnly: runner.mode == .desktop, localModel: runner.mode.model,
                                  agents: runner.available, running: runner.running,
                                  screen: canView, driverOpen: panelVisible(),
                                  controlPermission: desktop.hasControlPermission, controlPending: controlPending(),
                                  inputEnabled: allowControl,
                                  control: canControl,
                                  messages: canView ? runner.messages : [], queued: canView ? runner.queued : [])
                return send(.json(state))
            case ("GET", "/api/frame"):
                let generation = frameGeneration
                return desktop.frame { [weak self] frame in
                    guard let self, self.frameGeneration == generation,
                          self.pairing.accepts(req.token, peer: req.peer) else {
                        return send(.error(503, "Screen unavailable."))
                    }
                    guard self.desktop.canView else {
                        self.revoke()
                        return send(.error(401, "Pair this browser on the Mac."))
                    }
                    if !self.pointerHistory.isEmpty && !self.canControl { self.pointerHistory.clear() }
                    guard self.canView, let frame else { return send(.error(503, "Screen unavailable.")) }
                    let pointer = self.pointerHistory.frame(self.desktop.pointer)
                    send(Response(status: 200, type: "image/jpeg", data: frame, pointer: pointer))
                }
            case ("POST", "/api/input"):
                guard canControl else { return send(.error(403, "Allow Mouse and keyboard on the Mac.")) }
                guard !runner.running else { return send(.error(409, "Stop the task before taking control.")) }
                try sendInput(decoder.decode(DesktopInput.self, from: req.body), agent: false)
            case ("POST", "/api/chat"):
                let prompt = try decoder.decode(Prompt.self, from: req.body)
                guard let agent = prompt.agent ?? runner.mode.defaultAgent else {
                    return send(.error(403, "Chat is off in Desktop only mode."))
                }
                try runner.submit(agent: agent, text: prompt.text, desktopEnabled: canControl)
            case ("POST", "/api/unqueue"):
                let removal = try decoder.decode(Removal.self, from: req.body)
                guard runner.removeQueued(id: removal.id) else {
                    return send(.error(409, "That message is no longer queued."))
                }
            case ("POST", "/api/stop"):
                detachTools()
                runner.stop()
            case ("POST", "/api/clear"):
                detachTools()
                runner.clear()
            default:
                return send(.error(404, "Unknown route."))
            }
            send(ok)
        } catch is DecodingError { send(.error(400, "Invalid request.")) }
        catch { send(.error(400, error.localizedDescription)) }
    }
}
