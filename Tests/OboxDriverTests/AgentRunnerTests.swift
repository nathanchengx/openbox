import Foundation
import XCTest
@testable import OboxDriver

/// These CLI doubles never connect to an AI provider or invoke a real agent.
final class AgentRunnerTests: XCTestCase {
    private var folder: URL!
    private var runner: AgentRunner!
    private let codexID = "0199a213-81c0-7800-8aa1-bbab2a035a53"
    private let claudeID = "2199a213-81c0-7800-8aa1-bbab2a035a55"

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("Open Box test \(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        runner = AgentRunner(workspace: folder, searchPaths: [folder.path])
    }

    override func tearDownWithError() throws {
        runner.stop()
        runner = nil
        try FileManager.default.removeItem(at: folder)
    }

    private func install(_ name: String, _ body: String) throws {
        let url = folder.appendingPathComponent(name)
        let script = """
        #!/bin/sh
        printf '%s\\n' "$@" > flags
        /bin/cat > prompt
        \(body)
        """
        try script.write(to: url, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
    }

    private func file(_ name: String) throws -> String {
        try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
    }

    private func waitForTask() {
        let deadline = Date().addingTimeInterval(4)
        while runner.running && Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.01))
        }
        XCTAssertFalse(runner.running)
    }

    func testInputIsNeverInterpretedAsCommandOrOption() throws {
        XCTAssertEqual(runner.available, [])
        try install("codex", """
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"ok"}}'
        """)
        XCTAssertEqual(runner.available, ["codex"])
        XCTAssertThrowsError(try runner.start(agent: "./codex", text: "no"))
        XCTAssertThrowsError(try runner.start(agent: "claude", text: "no"))
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "   "))
        XCTAssertThrowsError(try runner.start(agent: "codex", text: String(repeating: "a", count: 16_385)))
        let text = "--help; $(/usr/bin/touch unexpected)\nnext line 🧰"
        try runner.start(agent: "codex", text: text)
        waitForTask()
        XCTAssertEqual(try file("prompt"), text)
        XCTAssertFalse(try file("flags").contains("--help"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("unexpected").path))
        XCTAssertEqual(runner.messages.map(\.text), [text, "ok"])
        XCTAssertFalse(try file("flags").contains("mcp_servers"))
    }

    func testSeparateSessionResumptionClearAndPerRunDesktopCapability() throws {
        try install("codex", """
        printf '%s\\n' '{"type":"thread.started","thread_id":"\(codexID)"}'
        printf '%s\\n' '{"type":"item.completed","item":{"type":"command_execution","text":"hidden"}}'
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"done"}}'
        printf '%s\\n' '{"type":"turn.completed"}'
        """)
        try install("claude", """
        printf '%s' '{"type":"result","session_id":"\(claudeID)","is_error":false,"result":"ready"}'
        """)
        runner.desktopServer = {
            DesktopServer(command: "/Applications/Open Box Driver", arguments: ["--desktop-tools"],
                          environment: ["OBOX_PORT": "test-local-capability"])
        }
        for name in ["codex", "claude", "codex", "claude"] {
            try runner.start(agent: name, text: "do it")
            waitForTask()
            let flags = try file("flags")
            XCTAssertTrue(flags.contains("--desktop-tools"))
            XCTAssertFalse(flags.contains("test-local-capability"))
            XCTAssertFalse(flags.contains("dangerously"))
            let repeated = runner.messages.count > 4
            XCTAssertEqual(flags.contains(codexID), repeated && name == "codex")
            XCTAssertEqual(flags.contains(claudeID), repeated && name == "claude")
            XCTAssertEqual(runner.messages.last?.text, name == "codex" ? "done" : "ready")
        }
        runner.clear()
        XCTAssertTrue(runner.messages.isEmpty)
        runner.desktopServer = nil
        try runner.start(agent: "claude", text: "again")
        waitForTask()
        XCTAssertFalse(try file("flags").contains("resume"))
        XCTAssertFalse(try file("flags").contains("--desktop-tools"))
    }

    func testOneTaskAtATimeAndStop() throws {
        try install("codex", "exec /bin/sleep 60")
        try runner.start(agent: "codex", text: "first")
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "second"))
        runner.stop()
        waitForTask()
        XCTAssertEqual(runner.messages.last?.role, "error")
        XCTAssertEqual(runner.messages.last?.text, "Task stopped.")
    }

    func testClearDuringTaskDiscardsItsCompletion() throws {
        try install("claude", "exec /bin/sleep 60")
        try runner.start(agent: "claude", text: "private")
        runner.clear()
        waitForTask()
        XCTAssertTrue(runner.messages.isEmpty)
    }

    func testLargeToolOutputAndFailuresDoNotLeak() throws {
        try install("codex", """
        /usr/bin/head -c 1500000 /dev/zero
        printf '\\n%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"complete"}}'
        """)
        try runner.start(agent: "codex", text: "task")
        waitForTask()
        XCTAssertEqual(runner.messages.last?.text, "complete")
        try install("claude", """
        echo 'private log' >&2
        echo '{"type":"result","is_error":true,"result":"private log"}'
        exit 1
        """)
        try runner.start(agent: "claude", text: "task")
        waitForTask()
        XCTAssertEqual(runner.messages.last?.role, "error")
        XCTAssertFalse(runner.messages.last?.text.contains("private log") ?? true)
    }

    func testDefaultAgentForBrowserAndTasks() throws {
        XCTAssertEqual(runner.mode, .codex)
        XCTAssertNil(AgentMode.desktop.defaultAgent)
        XCTAssertEqual(AgentMode.ollama("local").defaultAgent, "codex")
        try install("codex", #"echo '{"type":"item.completed","item":{"type":"agent_message","text":"ok"}}'"#)
        try install("claude", #"echo '{"type":"result","is_error":false,"result":"ok"}'"#)
        for (mode, agent) in [(AgentMode.codex, "codex"), (.claude, "claude")] {
            runner = AgentRunner(workspace: folder, searchPaths: [folder.path], mode: mode)
            let session = Session(runner: runner, desktop: FakeDesktop())
            session.invite()
            let code = try XCTUnwrap(session.pairing.code)
            let pair = Request(method: "POST", path: "/api/pair", headers: [:],
                               body: try JSONEncoder().encode(["code": code]))
            var cookie: String?
            session.handle(pair) { cookie = $0.cookie }
            let headers = ["cookie": "__Host-obox=" + (try XCTUnwrap(cookie))]
            let state = Request(method: "GET", path: "/api/state", headers: headers, body: Data())
            var response: Response?
            session.handle(state) { response = $0 }
            let data = try XCTUnwrap(response).data
            let info = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(info["defaultAgent"] as? String, agent)
            XCTAssertEqual(info["agents"] as? [String], ["codex", "claude"])
            XCTAssertNil(info["workspace"])
            let task = Request(method: "POST", path: "/api/chat", headers: headers,
                               body: try JSONEncoder().encode(["text": "hello"]))
            session.handle(task) { XCTAssertEqual($0.status, 200) }
            waitForTask()
            XCTAssertEqual(runner.messages.last?.agent, agent)
            XCTAssertEqual(runner.messages.last?.text, "ok")
        }
    }

    func testOnlyHostCanChooseAgentMode() throws {
        try install("codex", """
        printf '%s' '{"type":"item.completed","item":{"type":"agent_message","text":"ok"}}'
        """)
        try install("claude", "exit 1")
        runner = AgentRunner(workspace: folder, searchPaths: [folder.path], mode: .desktop)
        XCTAssertEqual(runner.available, [])
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "no"))
        XCTAssertThrowsError(try runner.start(agent: "claude", text: "no"))
        let model = "local:4b"
        runner = AgentRunner(workspace: folder, searchPaths: [folder.path], mode: .ollama(model))
        XCTAssertEqual(runner.available, ["codex"])
        XCTAssertThrowsError(try runner.start(agent: "claude", text: "no"))
        try runner.start(agent: "codex", text: "hello")
        waitForTask()
        let flags = try file("flags")
        XCTAssertTrue(flags.contains("--oss\n--local-provider\nollama\n--model\nlocal:4b"))
        XCTAssertEqual(runner.messages.last?.text, "ok")
    }

    func testModelListSkipsCloudAndInvalidEntries() throws {
        let catalog = Data(#"{"models":[{"name":"local:4b"},{"name":"remote","remote_host":"https://example.org"},{"name":"hosted:cloud"},{"name":"--flag"}]}"#.utf8)
        XCTAssertEqual(try Ollama.names(from: catalog), ["local:4b"])
    }
}
