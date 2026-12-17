import AppKit
import ServiceManagement
import SwiftUI

final class Driver: ObservableObject {
    // Preserve workspaces and the local HTTPS identity from earlier releases.
    static let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Obox", isDirectory: true)
    static let port: UInt16 = 9437
    private var server: LocalServer?
    private var active: Session?
    private let desktop = Desktop()
    private var timer: Timer?
    private var startup = UUID()
    private var previouslyPaired = false
    var updateIcon: (Bool) -> Void = { _ in }
    var hidePanel: () -> Void = {}
    var panelVisible: () -> Bool = { false }

    @Published var address: LocalAddress
    @Published var choices: [LocalAddress]
    @Published var workspace: URL
    @Published var screen = false
    @Published var control = false
    @Published var sharing = false
    @Published var starting = false
    @Published var error: String?
    @Published var fingerprint = ""
    @Published var code: String?
    @Published var paired = false
    @Published var running = false
    @Published var expiry = Date.distantPast
    @Published var agents: [String] = []
    @Published var mode: AgentMode = {
        let saved = UserDefaults.standard.data(forKey: "agentMode") ?? Data()
        return (try? JSONDecoder().decode(AgentMode.self, from: saved)) ?? .installed
    }() {
        didSet {
            UserDefaults.standard.set(try? JSONEncoder().encode(mode), forKey: "agentMode")
            error = nil
        }
    }
    @Published var models: [String] = []
    @Published var checkingModels = false
    @Published var pickingModel = false

    var modeLabel: String {
        switch mode {
        case .desktop: return "Desktop only"
        case .ollama: return "Codex + Ollama"
        case .installed:
            return agents.isEmpty ? "None detected" :
                agents.map { $0 == "codex" ? "Codex" : "Claude Code" }.joined(separator: " · ")
        }
    }

    func findModels() {
        guard !sharing, !starting, !checkingModels else { return }
        error = nil
        checkingModels = true
        Task { @MainActor in
            defer { checkingModels = false }
            do {
                models = try await Ollama.localModels()
                guard !models.isEmpty else { throw DriverError("No downloaded models found. Add a local model to Ollama first.") }
                pickingModel = true
            } catch {
                self.error = (error as? DriverError)?.errorDescription ?? "Open Ollama on this Mac, then try again."
            }
        }
    }
    @Published var login = SMAppService.mainApp.status == .enabled
    var url: String { "https://\(address.ip):\(Self.port)" }

    init() {
        let list = LocalAddress.available() + [.loopback]
        choices = list
        address = list.first { !$0.usesSharedRange } ?? .loopback
        let path = UserDefaults.standard.url(forKey: "workspace") ?? Self.base.appendingPathComponent("Workspace")
        workspace = path
        agents = AgentRunner(workspace: path).available
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }

    func chooseFolder() {
        guard !sharing && !starting else { return }
        let chooser = NSOpenPanel()
        chooser.canChooseDirectories = true
        chooser.canChooseFiles = false
        chooser.canCreateDirectories = true
        chooser.allowsMultipleSelection = false
        chooser.prompt = "Choose workspace"
        if chooser.runModal() == .OK, let folder = chooser.url {
            workspace = folder
            UserDefaults.standard.set(folder, forKey: "workspace")
        }
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            login = SMAppService.mainApp.status == .enabled
        } catch { self.error = "Move Open Box Driver to Applications and check Login Items in System Settings." }
    }

    func setAccess(screen: Bool, control: Bool) {
        error = nil
        if screen && !self.screen && !desktop.canView {
            desktop.requestView()
            if !desktop.canView {
                error = "Allow Screen Recording for Open Box Driver in Privacy & Security, then reopen the app."
                return
            }
        }
        if control && !desktop.canControl {
            desktop.requestControl()
            if !desktop.canControl {
                error = "Allow Accessibility for Open Box Driver in Privacy & Security, then enable control here."
                return
            }
        }
        if !screen || !control { active?.detachTools() }
        self.screen = screen
        self.control = screen && control
        active?.shareScreen = screen
        active?.allowControl = self.control
    }

    func start() {
        guard server == nil && !starting else { return }
        starting = true
        error = nil
        let id = UUID()
        startup = id
        let target = workspace
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result<NetworkIdentity, Error> {
                if target == Driver.base.appendingPathComponent("Workspace") {
                    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
                }
                guard (try? target.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else {
                    throw DriverError("Select a workspace folder on this Mac.")
                }
                return try NetworkIdentity.load(directory: Driver.base.appendingPathComponent("Identity"))
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.startup == id else { return }
                do { try self.listen(result.get()) }
                catch { self.stop(); self.error = error.localizedDescription }
            }
        }
    }

    private func listen(_ identity: NetworkIdentity) throws {
        fingerprint = identity.fingerprint
        let session = Session(runner: AgentRunner(workspace: workspace, mode: mode), desktop: desktop)
        session.panelVisible = panelVisible
        session.shareScreen = screen
        session.allowControl = control
        session.onChange = { [weak self] in self?.sync() }
        let listener = try LocalServer(address: address, port: Self.port, identity: identity, handler: session.handle)
        server = listener
        active = session
        listener.start(ready: { [weak self] in
            guard let self else { return }
            self.starting = false
            self.sharing = true
            self.updateIcon(true)
            self.invite()
        }, failure: { [weak self] reason in
            self?.stop()
            self?.error = "Couldn’t share this Mac. \(reason)"
        })
    }

    func invite() { active?.invite() }

    func stopTask() {
        active?.detachTools()
        active?.runner.stop()
    }

    func stop() {
        startup = UUID()
        server?.stop()
        server = nil
        active?.onChange = {}
        active?.revoke()
        active = nil
        code = nil
        sharing = false
        starting = false
        screen = false
        control = false
        previouslyPaired = false
        paired = false
        running = false
        updateIcon(false)
    }

    private func sync() {
        guard let session = active else { return }
        let pairing = session.pairing
        if previouslyPaired && !pairing.paired {
            previouslyPaired = false
            setAccess(screen: false, control: false)
            session.revoke()
            return
        }
        let newCode = pairing.expires > Date() ? pairing.code : nil
        if code != newCode { code = newCode }
        if paired != pairing.paired {
            paired = pairing.paired
            if paired { hidePanel() }
        }
        previouslyPaired = paired
        if expiry != pairing.expires { expiry = pairing.expires }
        if running != session.runner.running { running = session.runner.running }
        if !running { session.detachTools() }
    }

    private func refresh() {
        let available = LocalAddress.available() + [.loopback]
        if choices != available { choices = available }
        if !choices.contains(address) {
            if sharing || starting {
                stop()
                error = "Network changed. Start sharing again to pair."
            }
            address = choices.first { !$0.usesSharedRange } ?? .loopback
        }
        let found = AgentRunner(workspace: workspace).available
        if agents != found { agents = found }
        sync()
    }
}
