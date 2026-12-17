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
    private let desktop: DesktopService
    private let networkAddresses: () -> [LocalAddress]
    private var timer: Timer?
    private var sharingActivity: NSObjectProtocol?
    private var startup = UUID()
    var updateIcon: (Bool) -> Void = { _ in }
    var showRequest: () -> Void = {}
    var hidePanel: () -> Void = {}
    var panelVisible: () -> Bool = { false }

    // The listener stays on loopback until the user selects a network.
    // Bonjour may prompt for Local Network access after Start sharing.
    @Published private(set) var address: LocalAddress = .loopback
    @Published private(set) var choices: [LocalAddress]
    let workspace = Driver.base.appendingPathComponent("Workspace", isDirectory: true)
    @Published private(set) var screenAllowed: Bool
    @Published private(set) var needsScreenPermission = false
    @Published private(set) var needsControlPermission = false
    @Published private(set) var control = false
    private var controlDeadline: Date?
    @Published var sharing = false
    @Published var starting = false
    @Published var error: String?
    @Published var fingerprint = ""
    @Published var code: String?
    @Published var pending: Pairing.Pending?
    @Published var paired = false
    @Published var running = false
    @Published var expiry = Date.distantPast
    @Published var agents: [String] = []
    @Published var mode: AgentMode = {
        let saved = UserDefaults.standard.data(forKey: "agentMode") ?? Data()
        return (try? JSONDecoder().decode(AgentMode.self, from: saved)) ?? .codex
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
        case .codex: return "Codex"
        case .claude: return "Claude Code"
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
    @Published private(set) var shortNameAvailable = false
    private var browserAddress: BrowserAddress {
        BrowserAddress(address: address, port: Self.port, aliasActive: shortNameAvailable)
    }
    // After pairing, show the exact address that owns this browser’s cookie.
    var url: String { "https://" + (active?.browserHost ?? browserAddress.preferred) }
    var numericURL: String { "https://" + browserAddress.numeric }

    init(desktop: DesktopService = Desktop(), networkAddresses: @escaping () -> [LocalAddress] = LocalAddress.available) {
        self.desktop = desktop
        self.networkAddresses = networkAddresses
        screenAllowed = desktop.hasScreenPermission
        choices = networkAddresses()
        agents = AgentRunner(workspace: workspace).available
        let refreshTimer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(refreshTimer, forMode: .common)
        timer = refreshTimer
    }

    deinit {
        timer?.invalidate()
        endSharingActivity()
    }

    private func endSharingActivity() {
        if let sharingActivity { ProcessInfo.processInfo.endActivity(sharingActivity) }
        sharingActivity = nil
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() }
            else { try SMAppService.mainApp.unregister() }
            if SMAppService.mainApp.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            login = SMAppService.mainApp.status == .enabled
        } catch { self.error = "Move Open Box Driver to Applications and check Login Items in System Settings." }
    }

    // A shared address or several interfaces need an explicit choice.
    var singlePrivateNetwork: LocalAddress? {
        guard choices.count == 1, let only = choices.first, !only.usesSharedRange else { return nil }
        return only
    }

    func allowLocalNetwork(_ choice: LocalAddress) {
        guard !sharing, !starting, address == .loopback, choice != .loopback else { return }
        guard choices.contains(choice), networkAddresses().contains(choice) else {
            refreshNetwork()
            error = "Network changed. Choose a trusted network again."
            return
        }
        address = choice
        error = nil
    }

    func turnOffLocalNetwork() {
        guard address != .loopback else { return }
        if sharing || starting { stop() }
        else { address = .loopback }
    }

    @discardableResult
    func refreshNetwork() -> Bool {
        let available = networkAddresses()
        if choices != available { choices = available }
        guard address == .loopback || available.contains(address) else {
            turnOffLocalNetwork()
            error = "Network changed. Allow Local network again to pair another device."
            return false
        }
        return true
    }

    // Both Allow and Start sharing are local actions. Approving Screen
    // Recording alone never starts the listener or creates an invitation.
    func requestScreenPermission() {
        guard !starting, !sharing else { return }
        if !desktop.hasScreenPermission { desktop.requestView() }
        screenAllowed = desktop.hasScreenPermission
        needsScreenPermission = !screenAllowed
    }

    private func requireScreenPermission() -> Bool {
        guard desktop.hasScreenPermission else {
            stop()
            screenAllowed = false
            needsScreenPermission = true
            return false
        }
        guard desktop.canView else {
            stop()
            error = "Unlock this Mac before sharing."
            return false
        }
        if !screenAllowed { screenAllowed = true }
        if needsScreenPermission { needsScreenPermission = false }
        return true
    }

    func showScreenSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }

    func showControlSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    // Only a local Allow action can request mouse and keyboard access.
    func setControl(_ enabled: Bool) {
        if enabled {
            guard !starting, !sharing || requireScreenPermission() else { return }
            if !desktop.hasControlPermission { desktop.requestControl() }
            guard desktop.hasControlPermission else {
                // Only a recent local Allow click can complete asynchronously.
                controlDeadline = Date().addingTimeInterval(120)
                needsControlPermission = true
                return
            }
        } else {
            active?.detachTools()
        }
        controlDeadline = nil
        needsControlPermission = false
        control = enabled
        active?.allowControl = enabled
    }

    // A lock or loss of Screen Recording ends the whole session.
    func refreshPermissions(now: Date = Date()) {
        let allowed = desktop.hasScreenPermission
        if (sharing || starting) && (!allowed || !desktop.canView) {
            stop()
            needsScreenPermission = !allowed
        }
        if screenAllowed != allowed { screenAllowed = allowed }
        if needsScreenPermission && allowed { needsScreenPermission = false }
        if control && !desktop.hasControlPermission {
            setControl(false)
        } else if let deadline = controlDeadline {
            if now >= deadline {
                setControl(false)
            } else if !starting && desktop.hasControlPermission {
                setControl(true)
            }
        }
    }

    func start() {
        guard server == nil, !starting, refreshNetwork() else { return }
        refreshPermissions()
        error = nil
        requestScreenPermission()
        guard requireScreenPermission() else { return }
        starting = true
        let id = UUID()
        startup = id
        let target = workspace
        let selected = address
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result<NetworkIdentity, Error> {
                _ = try PrivateDirectory(target)
                return try NetworkIdentity.load(directory: Driver.base.appendingPathComponent("Identity"), address: selected)
            }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.startup == id else { return }
                do { try self.listen(result.get()) }
                catch { self.stop(); self.error = error.localizedDescription }
            }
        }
    }

    private func listen(_ identity: NetworkIdentity) throws {
        guard refreshNetwork(), requireScreenPermission() else { return }
        fingerprint = identity.fingerprint
        let session = Session(runner: AgentRunner(workspace: workspace, mode: mode), desktop: desktop)
        session.panelVisible = panelVisible
        session.allowControl = control && desktop.hasControlPermission
        session.onChange = { [weak self] in self?.sync() }
        let listener = try LocalServer(address: address, port: Self.port, identity: identity, handler: session.handle)
        server = listener
        active = session
        listener.start(ready: { [weak self] in
            guard let self, self.refreshNetwork(), self.requireScreenPermission() else { return }
            self.starting = false
            self.sharing = true
            self.updateIcon(true)
            self.invite()
            self.server?.advertise { [weak self] endpoint in
                guard let self, self.sharing else { return }
                if !endpoint.aliasActive, self.active?.browserHost == endpoint.named {
                    self.stop()
                    self.error = "The local name is no longer available. Start sharing again and scan the QR code."
                    return
                }
                self.shortNameAvailable = endpoint.aliasActive
            }
        }, failure: { [weak self] reason in
            self?.stop()
            self?.error = "Couldn’t share this Mac. \(reason)"
        })
    }

    private func invite() {
        guard sharing, refreshNetwork(), requireScreenPermission() else { return }
        active?.invite()
    }

    func approve(_ id: UUID) {
        guard sharing, panelVisible(), pending?.id == id, refreshNetwork(), requireScreenPermission() else { return }
        active?.approve(id)
    }

    func deny(_ id: UUID) {
        guard pending?.id == id else { return }
        stop()
    }

    func stopTask() {
        active?.detachTools()
        active?.runner.stop()
    }

    func stop() {
        endSharingActivity()
        startup = UUID()
        server?.stop()
        server = nil
        shortNameAvailable = false
        active?.onChange = {}
        active?.revoke()
        active = nil
        address = .loopback
        code = nil
        pending = nil
        fingerprint = ""
        expiry = .distantPast
        sharing = false
        starting = false
        control = false
        controlDeadline = nil
        needsControlPermission = false
        paired = false
        running = false
        updateIcon(false)
    }

    private func sync() {
        guard let session = active else { return }
        if control != session.allowControl { control = session.allowControl }
        let pairing = session.pairing
        let newCode = pairing.expires > Date() ? pairing.code : nil
        if code != newCode { code = newCode }
        if pending != pairing.pending {
            pending = pairing.pending
            if let pending, !pending.approved, !panelVisible() { showRequest() }
        }
        if paired && !pairing.paired { setControl(false) }
        if paired != pairing.paired {
            paired = pairing.paired
            if paired {
                // Keep serving the paired browser when the last window disappears.
                // Do not prevent sleep, lock, or display power management.
                sharingActivity = ProcessInfo.processInfo.beginActivity(
                    options: .userInitiatedAllowingIdleSystemSleep, reason: "Sharing the Mac display with a paired browser")
                hidePanel()
            } else {
                endSharingActivity()
            }
        }
        if !paired, expiry != pairing.expires { expiry = pairing.expires }
        if running != session.runner.running { running = session.runner.running }
    }

    private func refresh() {
        refreshPermissions()
        refreshNetwork()
        // Let the network handler finish sending a final response after revocation.
        if sharing, active?.pairing.expired == true { stop() }
        let found = AgentRunner(workspace: workspace).available
        if agents != found { agents = found }
        sync()
    }
}
