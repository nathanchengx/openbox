import Darwin
import Foundation

enum AgentMode: Equatable, Codable {
    case codex
    case claude
    case desktop
    case ollama(String)

    var defaultAgent: String? {
        switch self {
        case .codex, .ollama: return "codex"
        case .claude: return "claude"
        case .desktop: return nil
        }
    }

    var model: String? {
        if case .ollama(let name) = self { return name }
        return nil
    }
}

struct ChatMessage: Codable {
    let role: String
    let text: String
    let agent: String
}

/// The host creates a fresh, revocable local capability for each desktop-enabled turn.
struct DesktopServer {
    let command: String
    let arguments: [String]
    let environment: [String: String]
}

private struct RunnerError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// Main-thread owner of one task at a time. Only the CLI manages its own credentials
/// and transcripts. Open Box remembers the IDs it started, never the user's "last" session.
final class AgentRunner {
    let workspace: URL
    let mode: AgentMode
    var desktopServer: (() -> DesktopServer?)?
    private(set) var messages: [ChatMessage] = []
    private let paths: [String]
    private var sessions: [String: String] = [:]
    private var process: Process?
    private var cancellation: String?
    private var discardResult = false

    var running: Bool { process != nil }
    var available: [String] {
        let names: [String]
        switch mode {
        case .codex, .claude: names = ["codex", "claude"]
        case .desktop: names = []
        case .ollama: names = ["codex"]
        }
        return names.filter { executable(for: $0) != nil }
    }

    init(workspace: URL, searchPaths: [String]? = nil, mode: AgentMode = .codex) {
        self.mode = mode
        self.workspace = workspace
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let defaults = [
            "\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", "\(home)/.npm-global/bin",
            "/usr/bin", "/bin", "/usr/sbin", "/sbin"
        ]
        let inherited = ProcessInfo.processInfo.environment["PATH"]?.split(separator: ":").map(String.init) ?? []
        // Never look for tools relative to the working directory.
        paths = (searchPaths ?? (defaults + inherited)).filter { $0.hasPrefix("/") }
    }

    private func executable(for agent: String) -> URL? {
        guard agent == "codex" || agent == "claude" else { return nil }
        for path in paths {
            let url = URL(fileURLWithPath: path, isDirectory: true).appendingPathComponent(agent)
            if FileManager.default.isExecutableFile(atPath: url.path) { return url }
        }
        return nil
    }

    func start(agent: String, text: String) throws {
        guard !running else { throw RunnerError("An agent is already working.") }
        guard available.contains(agent), let executable = executable(for: agent) else {
            throw RunnerError("Install Codex or Claude Code and sign in on the Mac first.")
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.utf8.count <= 16_384 else {
            throw RunnerError("Send a message between 1 byte and 16 KB.")
        }
        var isDirectory: ObjCBool = false
        guard workspace.isFileURL, FileManager.default.fileExists(atPath: workspace.path, isDirectory: &isDirectory),
              isDirectory.boolValue else { throw RunnerError("Restart sharing on the Mac to restore the working directory.") }

        let task = Process()
        let desktop = desktopServer?()
        task.executableURL = executable
        task.currentDirectoryURL = workspace
        task.arguments = try arguments(for: agent, desktop: desktop)
        let allowed = ["HOME", "USER", "LOGNAME", "LANG", "LC_ALL", "TMPDIR", "SHELL", "CODEX_HOME",
                       "CLAUDE_CONFIG_DIR", "XDG_CONFIG_HOME"]
        var environment = ProcessInfo.processInfo.environment.filter { allowed.contains($0.key) }
        environment["PATH"] = paths.joined(separator: ":")
        environment["ENABLE_CLAUDEAI_MCP_SERVERS"] = "false"
        environment.merge(desktop?.environment ?? [:]) { _, new in new }
        task.environment = environment

        let input = Pipe(), output = Pipe()
        task.standardInput = input
        task.standardOutput = output
        // Never forward raw CLI logs, tool output or local environment details to the browser.
        task.standardError = FileHandle.nullDevice
        do { try task.run() }
        catch { throw RunnerError("Could not start \(agent). Check the installation on the Mac.") }

        process = task
        cancellation = nil
        discardResult = false
        append("user", text, agent)
        DispatchQueue.global(qos: .userInitiated).async {
            let writer = input.fileHandleForWriting
            // The CLI can exit before reading stdin (for example, after a failed sign-in).
            _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
            try? writer.write(contentsOf: Data(text.utf8))
            try? writer.close()
        }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = AgentOutput.read(output.fileHandleForReading, from: task, agent: agent)
            task.waitUntilExit()
            DispatchQueue.main.async {
                self?.finish(task, result: result, agent: agent)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1800) { [weak self, weak task] in
            guard let self, let task, self.process === task else { return }
            self.cancel("Task timed out after 30 minutes.")
        }
    }

    func stop() { cancel("Task stopped.") }

    func clear() {
        if running {
            discardResult = true
            stop()
        }
        messages.removeAll()
        sessions.removeAll()
    }

    private func cancel(_ message: String) {
        guard let task = process, cancellation == nil else { return }
        cancellation = message
        Self.signal(task, SIGTERM)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak task] in
            if let task { Self.signal(task, SIGKILL) }
        }
    }

    private static func signal(_ task: Process, _ signal: Int32) {
        guard task.isRunning else { return }
        // Foundation normally launches a new process group. Include child tools only
        // if this CLI is the group leader, never the driver's own process group.
        let pid = task.processIdentifier
        guard pid > 1 else { return }
        kill(getpgid(pid) == pid ? -pid : pid, signal)
    }

    private func arguments(for agent: String, desktop: DesktopServer?) throws -> [String] {
        if agent == "codex" {
            var args = ["exec", "--skip-git-repo-check", "--ignore-user-config", "--sandbox", "workspace-write", "--json"]
            if let model = mode.model {
                args += ["--oss", "--local-provider", "ollama", "--model", model]
            }
            if let desktop {
                // JSON-escaped strings and arrays are also valid TOML. Forward environment
                // variables by name only so their values never appear in the process list.
                args += ["-c", "mcp_servers.obox.command=\(try json(desktop.command))",
                         "-c", "mcp_servers.obox.args=\(try json(desktop.arguments))",
                         "-c", "mcp_servers.obox.env_vars=\(try json(desktop.environment.keys.sorted()))"]
            }
            if let session = sessions[agent] { args += ["resume", session] }
            return args + ["-"]
        }

        var args = ["--print", "--output-format", "json", "--strict-mcp-config",
                    "--setting-sources", "", "--disable-slash-commands", "--permission-mode", "dontAsk"]
        if let desktop {
            var env: [String: String] = [:]
            for name in desktop.environment.keys { env[name] = "${\(name)}" }
            let config: [String: Any] = ["command": desktop.command, "args": desktop.arguments, "env": env]
            let tools = ["screenshot", "click", "type_text", "key", "scroll"].map { "mcp__obox__\($0)" }
            args += ["--mcp-config", try json(["mcpServers": ["obox": config]]),
                     "--allowedTools", tools.joined(separator: ",")]
        }
        if let session = sessions[agent] { args += ["--resume", session] }
        return args
    }

    private func json(_ value: Any) throws -> String {
        let data = try JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed, .withoutEscapingSlashes])
        return String(decoding: data, as: UTF8.self)
    }

    private func finish(_ task: Process, result: AgentOutput, agent: String) {
        guard process === task else { return }
        process = nil
        guard !discardResult else { return }
        if let cancellation {
            append("error", cancellation, agent)
        } else if task.terminationStatus == 0, let reply = result.reply, !reply.isEmpty {
            if let session = result.session { sessions[agent] = session }
            append("assistant", reply, agent)
        } else {
            if let model = mode.model {
                append("error", "No reply from local Codex. Check that Ollama is running and \(model) is installed with tool support.", agent)
                return
            }
            let name = agent == "codex" ? "Codex" : "Claude Code"
            append("error", "\(name) returned no answer. Check its sign-in and usage limits on the Mac. Clear the conversation to start a new session.", agent)
        }
    }

    private func append(_ role: String, _ text: String, _ agent: String) {
        messages.append(ChatMessage(role: role, text: text, agent: agent))
        if messages.count > 40 { messages.removeFirst(messages.count - 40) }
    }

    deinit {
        if let process { Self.signal(process, SIGKILL) }
    }
}

/// Codex sends one JSON record per event. Claude sends a single JSON result.
/// Ignore tool records and cap even an unterminated line from a malfunctioning CLI.
private struct AgentOutput {
    var session: String?
    var reply: String?

    static func read(_ handle: FileHandle, from task: Process, agent: String) -> AgentOutput {
        defer { try? handle.close() }
        var result = AgentOutput()
        var line = Data()
        var oversized = false
        var descriptor = pollfd(fd: handle.fileDescriptor, events: Int16(POLLIN), revents: 0)
        // A background tool can inherit stdout and keep the pipe open after the CLI
        // exits. Drain any remaining bytes without waiting indefinitely for EOF.
        while true {
            let ready = poll(&descriptor, 1, 250)
            if ready < 0 && errno == EINTR { continue }
            if ready == 0 && task.isRunning { continue }
            guard ready > 0, let chunk = try? handle.read(upToCount: 32_768), !chunk.isEmpty else { break }
            var start = chunk.startIndex
            while start < chunk.endIndex {
                let end = chunk[start...].firstIndex(of: 10) ?? chunk.endIndex
                if line.count + end - start > 1_048_576 { oversized = true }
                if !oversized { line.append(chunk[start..<end]) }
                if end != chunk.endIndex {
                    if !oversized { result.accept(line, agent: agent) }
                    line.removeAll(keepingCapacity: true)
                    oversized = false
                }
                start = end + 1
            }
        }
        if !oversized && !line.isEmpty { result.accept(line, agent: agent) }
        return result
    }

    private mutating func accept(_ line: Data, agent: String) {
        guard let event = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
              let type = event["type"] as? String else { return }
        var text: String?
        if agent == "codex" {
            if type == "thread.started", let id = event["thread_id"] as? String, UUID(uuidString: id) != nil {
                session = id
            } else if type == "item.completed", let item = event["item"] as? [String: Any],
                      item["type"] as? String == "agent_message" {
                text = item["text"] as? String
            } else if type == "turn.failed" { reply = nil }
        } else if type == "result", event["is_error"] as? Bool != true {
            if let id = event["session_id"] as? String, UUID(uuidString: id) != nil { session = id }
            text = event["result"] as? String
        }
        if let text {
            reply = text.utf8.count <= 32_768 ? text : String(decoding: text.utf8.prefix(32_768), as: UTF8.self) + "…"
        }
    }
}
