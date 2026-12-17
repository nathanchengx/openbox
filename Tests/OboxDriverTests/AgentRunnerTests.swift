import Foundation
import XCTest
@testable import OboxDriver

/// These CLI doubles never connect to an AI provider or invoke a real agent.
final class AgentRunnerTests: XCTestCase {
    private var root: URL!
    private var bin: URL!
    private var folder: URL!
    private var runner: AgentRunner!
    private let codexID = "0199a213-81c0-7800-8aa1-bbab2a035a53"
    private let claudeID = "2199a213-81c0-7800-8aa1-bbab2a035a55"

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("Open Box test \(UUID())")
        folder = root.appendingPathComponent("work")
        bin = root.appendingPathComponent("bin")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        runner = AgentRunner(workspace: folder, searchPaths: [bin.path])
    }

    override func tearDownWithError() throws {
        runner.stop()
        runner = nil
        try FileManager.default.removeItem(at: root)
    }

    private func install(_ name: String, _ body: String) throws {
        let url = bin.appendingPathComponent(name)
        let script = """
        #!/bin/sh
        printf '%s\\n' "$@" > flags
        printf '%s' "$PATH" > path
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

    func testSearchAllowsSafeLinksAndSkipsWorkspaceAndWritableLocations() throws {
        let fm = FileManager.default
        let alias = bin.appendingPathComponent("codex")
        let installed = root.appendingPathComponent("package")
        let inWorkspace = folder.appendingPathComponent("codex")
        try install("codex", "exit 0")
        try fm.moveItem(at: alias, to: installed)
        try fm.createSymbolicLink(at: alias, withDestinationURL: installed)
        XCTAssertEqual(runner.available, ["codex"])
        try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: installed.path)
        XCTAssertEqual(runner.available, [])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: installed.path)
        try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: bin.path)
        XCTAssertEqual(runner.available, [])
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: bin.path)
        XCTAssertEqual(runner.available, ["codex"])
        try fm.removeItem(at: alias)
        try fm.moveItem(at: installed, to: inWorkspace)
        try fm.createSymbolicLink(at: alias, withDestinationURL: inWorkspace)
        XCTAssertEqual(runner.available, [])
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "ignored"))
        let link = root.appendingPathComponent("linked-workspace")
        try fm.createSymbolicLink(at: link, withDestinationURL: folder)
        runner = AgentRunner(workspace: folder, searchPaths: [folder.path, link.path, ".", "bin"])
        XCTAssertEqual(runner.available, [])
        try install("claude", "exit 0")
        runner = AgentRunner(workspace: folder, searchPaths: [folder.path, link.path, bin.path])
        try runner.start(agent: "claude", text: "check")
        waitForTask()
        XCTAssertEqual(URL(fileURLWithPath: try file("path")).resolvingSymlinksInPath().path, bin.resolvingSymlinksInPath().path)
    }

    func testDesktopCleanupOnFailureStopAndCompletion() throws {
        var revoked = 0
        runner.desktopServer = {
            DesktopServer(command: "/test", arguments: [], environment: ["OBOX_PORT": "fake"])
        }
        runner.onDesktopEnd = { revoked += 1 }
        try install("codex", "exit 1")
        let broken = bin.appendingPathComponent("codex")
        try "#!/nonexistent-open-box-interpreter\n".write(to: broken, atomically: false, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: broken.path)
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "do not start"))
        XCTAssertEqual(revoked, 1)
        try install("codex", "exec /bin/sleep 60")
        try runner.start(agent: "codex", text: "stop")
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "busy"))
        XCTAssertEqual(revoked, 1)
        runner.stop()
        XCTAssertEqual(revoked, 2)
        waitForTask()
        XCTAssertEqual(revoked, 2)
        try install("codex", #"echo '{"type":"item.completed","item":{"type":"agent_message","text":"ok"}}'"#)
        try runner.start(agent: "codex", text: "finish")
        waitForTask()
        XCTAssertEqual(revoked, 3)
        runner.desktopServer = nil
        try runner.start(agent: "codex", text: "no desktop")
        waitForTask()
        XCTAssertEqual(revoked, 3)
    }

    func testBoundedRecordsRecoverAfterLongAndPartialInput() {
        var lines = BoundedLines(limit: 5)
        var result = [String]()
        func collect(_ line: Data) { result.append(String(decoding: line, as: UTF8.self)) }
        for part in ["yo\n123", "45\n123456", "78\nnext\nend"] {
            lines.read(Data(part.utf8), consume: collect)
        }
        lines.finish(collect)
        XCTAssertEqual(result, ["yo", "12345", "next", "end"])
        lines.read(Data(repeating: 65, count: 8192), consume: collect)
        lines.finish(collect)
        XCTAssertEqual(result.count, 4)
    }

    func testShortDesktopRequestsDoNotRequireClosingThePipe() throws {
        let pipe = Pipe()
        let prompt = expectation(description: "Read a complete request before EOF")
        let reader = pipe.fileHandleForReading
        try pipe.fileHandleForWriting.write(contentsOf: Data("ping\n".utf8))
        DispatchQueue.global().async {
            var lines = BoundedLines(limit: 65_536)
            _ = lines.readFrom(reader.fileDescriptor) { line in
                XCTAssertEqual(line, Data("ping".utf8))
                prompt.fulfill()
            }
        }
        wait(for: [prompt], timeout: 1)
        try pipe.fileHandleForWriting.close()
    }

    func testDesktopSchemaMatchesAcceptedInputs() {
        let input = DesktopTools.validatedInput
        XCTAssertNotNil(input("open_website", ["url": "https://www.instagram.com/"]))
        for bad in ["file:///tmp/test", "javascript:alert(1)", "https://", "https://user@host.com", "http://example.org"] {
            XCTAssertNil(input("open_website", ["url": bad]))
        }
        XCTAssertNotNil(input("screenshot", nil))
        XCTAssertNotNil(input("click", ["x": 0.1, "y": 1.0]))
        XCTAssertNotNil(input("type_text", ["text": "hello"]))
        XCTAssertNotNil(input("key", ["key": "return"]))
        XCTAssertNotNil(input("scroll", ["dy": -45]))
        XCTAssertNil(input("screenshot", ["unexpected": "value"]))
        XCTAssertNil(input("screenshot", "wrong type"))
        XCTAssertNil(input("scroll", ["dy": 50, "x": 0, "y": 0]))
        XCTAssertNil(input("key", ["key": "unsupported"]))
        XCTAssertNil(input("click", ["x": 2, "y": 0]))
        XCTAssertNil(input("click", ["x": true, "y": false]))
        XCTAssertNil(input("click", ["x": 0]))
        XCTAssertNil(input("type_text", ["text": String(repeating: "x", count: 1025)]))
        XCTAssertNil(input("unknown", nil))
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
            XCTAssertTrue(flags.contains("open_website"))
            XCTAssertTrue(flags.contains("open_app"))
            if name == "claude" {
                XCTAssertTrue(flags.contains("mcp__obox__drag"))
                XCTAssertTrue(flags.contains("mcp__obox__shortcut"))
            } else {
                XCTAssertTrue(flags.contains("--sandbox\nworkspace-write"))
                for tool in DesktopTools.names {
                    XCTAssertTrue(flags.contains("mcp_servers.obox.tools.\(tool).approval_mode=\"approve\""))
                }
                XCTAssertFalse(flags.contains("default_tools_approval_mode"))
            }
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
        XCTAssertTrue(try file("flags").contains("desktop control is off"))
        XCTAssertFalse(try file("flags").contains("approval_mode"))
    }

    func testFollowUpsResumeInOrderWithPerMessageControl() throws {
        try install("codex", """
        printf '%s\\n' '{"type":"thread.started","thread_id":"\(codexID)"}'
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"done"}}'
        """)
        let session = Session(runner: runner, desktop: FakeDesktop())
        let headers = ["cookie": "__Host-obox=" + (try pairBrowser(session))]
        func post(_ name: String, _ data: [String: String]) throws -> Int {
            var reply: Response?
            session.handle(Request(method: "POST", path: "/api/" + name, headers: headers,
                                   body: try JSONEncoder().encode(data))) { reply = $0 }
            return try XCTUnwrap(reply).status
        }
        session.allowControl = true
        for text in ["one", "remove", "two", "three"] {
            XCTAssertEqual(try post("chat", ["text": text]), 200)
        }
        XCTAssertEqual(runner.queued.map(\.text), ["remove", "two", "three"])
        let removal = ["id": try XCTUnwrap(runner.queued.first).id.uuidString]
        XCTAssertEqual(try post("unqueue", removal), 200)
        XCTAssertEqual(try post("unqueue", removal), 409)
        session.allowControl = false
        session.allowControl = true
        waitForTask()
        XCTAssertEqual(runner.messages.map(\.text), ["one", "done", "two", "done", "three", "done"])
        XCTAssertTrue(try file("flags").contains("resume"))
        XCTAssertTrue(try file("flags").contains(codexID))
        XCTAssertFalse(try file("flags").contains("--desktop-tools"))
        XCTAssertTrue(runner.queued.isEmpty)
    }

    func testQueuedMessagesBoundedAndCanceledByStop() throws {
        try install("codex", "exec /bin/sleep 60")
        try runner.submit(agent: "codex", text: "one", desktopEnabled: false)
        for i in 1...20 {
            try runner.submit(agent: "codex", text: String(i), desktopEnabled: false)
        }
        XCTAssertThrowsError(try runner.submit(agent: "codex", text: "overflow", desktopEnabled: false))
        runner.stop()
        XCTAssertTrue(runner.queued.isEmpty)
        waitForTask()
        XCTAssertEqual(runner.messages.map(\.role), ["user", "error"])
    }

    func testPosterLinkGoesToPreviewBeforeNextMessage() throws {
        let poster = folder.appendingPathComponent("A poster.png")
        try Data([1]).write(to: poster)
        try install("codex", """
        printf '%s\\n' '{"type":"item.completed","item":{"type":"agent_message","text":"[Open the poster](\(poster.path))"}}'
        """)
        let session = Session(runner: runner, desktop: FakeDesktop())
        _ = try pairBrowser(session)
        session.allowControl = true
        var launches = [MacLaunch]()
        session.launch = { target, done in
            launches.append(target)
            XCTAssertEqual(self.runner.queued.count, 1)
            DispatchQueue.main.async { done(true) }
        }
        try runner.submit(agent: "codex", text: "Show me the poster", desktopEnabled: true)
        try runner.submit(agent: "codex", text: "Show me the poster", desktopEnabled: false)
        waitForTask()
        XCTAssertEqual(launches, [.preview(poster.resolvingSymlinksInPath())])
        XCTAssertEqual(runner.messages[1].text, "Opened in Preview on your Mac.")
        XCTAssertTrue(runner.messages.last?.text.contains("allow Mouse and keyboard") == true)
        XCTAssertFalse(runner.messages.contains { $0.text.contains(poster.path) })
        withExtendedLifetime(session) {}
    }

    func testPreviewFallbackRejectsAmbiguousOrUnrelatedFiles() throws {
        let outside = root.appendingPathComponent("outside.png")
        let linked = folder.appendingPathComponent("link.png")
        try Data([1]).write(to: outside)
        try FileManager.default.createSymbolicLink(at: linked, withDestinationURL: outside)
        for file in [linked, outside] {
            XCTAssertNil(MacReply.requestedPreview(file.path, prompt: "Show me", workspace: folder, session: nil))
        }
        XCTAssertNil(MacReply.requestedPreview(outside.path, prompt: "Do not open that", workspace: root, session: nil))
        XCTAssertEqual(MacReply.localPath(in: "[A](/Users/a.png) [B](/Users/b.png)"), "")
        XCTAssertNil(MacReply.localPath(in: "[A](https://example.org/)"))
        XCTAssertNil(MacLaunch.previewURL("/bin/sh"))
        XCTAssertNil(MacLaunch.previewURL("test.png"))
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

    func testAgentLaunchWaitsForMacAndStopsAtPermissionBoundary() throws {
        try install("codex", "exec /bin/sleep 60")
        let desktop = FakeDesktop()
        let session = Session(runner: runner, desktop: desktop)
        _ = try pairBrowser(session)
        let makeServer = try XCTUnwrap(runner.desktopServer)
        XCTAssertNil(makeServer())
        session.allowControl = true
        session.panelVisible = { true }
        XCTAssertNil(makeServer())
        session.panelVisible = { false }
        var launches: [MacLaunch] = []
        session.launch = { target, complete in
            launches.append(target)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.04) { complete(target != .app("Missing")) }
        }
        var server: DesktopServer?
        runner.desktopServer = { server = makeServer(); return server }
        try runner.start(agent: "codex", text: "test")
        let port = try XCTUnwrap(server?.environment["OBOX_PORT"])
        func check(_ name: String, _ arguments: [String: String], success: Bool) {
            let done = expectation(description: name)
            DispatchQueue.global().async {
                let result = DesktopTools.call(port, ["name": name, "arguments": arguments])
                XCTAssertEqual(result["isError"] as? Bool ?? false, !success)
                done.fulfill()
            }
            wait(for: [done], timeout: 3)
        }
        let site = "https://www.facebook.com/"
        check("open_website", ["url": site], success: true)
        check("open_app", ["text": "Notes"], success: true)
        check("open_app", ["text": "Missing"], success: false)
        let poster = folder.appendingPathComponent("poster.png")
        try Data([1]).write(to: poster)
        check("show_file", ["path": poster.path], success: true)
        XCTAssertTrue(try file("flags").contains("You are Obox"))
        XCTAssertTrue(try file("flags").contains("show_file"))
        session.panelVisible = { true }
        check("show_file", ["path": poster.path], success: false)
        check("open_app", ["text": "Notes"], success: false)
        session.panelVisible = { false }
        desktop.hasControlPermission = false
        check("open_website", ["url": site], success: false)
        desktop.hasControlPermission = true
        runner.stop()
        waitForTask()
        check("open_app", ["text": "Notes"], success: false)
        XCTAssertEqual(launches, [.web(URL(string: site)!), .app("Notes"), .app("Missing"), .preview(poster.resolvingSymlinksInPath())])
        XCTAssertTrue(desktop.sent.isEmpty)
    }

    func testSuccessfulMCPClickAppearsInTheNextBrowserFrame() throws {
        try install("codex", "exec /bin/sleep 60")
        let desktop = FakeDesktop()
        let session = Session(runner: runner, desktop: desktop)
        let headers = ["cookie": "__Host-obox=" + (try pairBrowser(session))]
        session.allowControl = true
        let makeServer = try XCTUnwrap(runner.desktopServer)
        var server: DesktopServer?
        runner.desktopServer = { server = makeServer(); return server }
        try runner.start(agent: "codex", text: "test")
        let name = try XCTUnwrap(server?.environment["OBOX_PORT"])
        let finished = expectation(description: "Agent click")
        DispatchQueue.global().async {
            let reply = DesktopTools.call(name, ["name": "click", "arguments": ["x": 0.3, "y": 0.7]])
            XCTAssertNil(reply["isError"])
            finished.fulfill()
        }
        wait(for: [finished], timeout: 3)
        runner.stop()
        // The turn may end before the browser polls for its next frame.
        var response: Response?
        session.handle(Request(method: "GET", path: "/api/frame", headers: headers, body: Data())) { response = $0 }
        desktop.delayed?(Data([255, 216, 255]))
        let pointer = try XCTUnwrap(response?.pointer)
        XCTAssertEqual(pointer.clicks.count, 1)
        let click = try XCTUnwrap(pointer.clicks.first)
        XCTAssertTrue(click.agent)
        XCTAssertEqual(click.x, 0.3)
        XCTAssertEqual(click.y, 0.7)
        XCTAssertEqual(click.count, 1)
        waitForTask()
    }

    func testPanelKeepsHistoryAndLockStopsAnActiveTask() throws {
        try install("codex", "exec /bin/sleep 60")
        let desktop = FakeDesktop()
        let session = Session(runner: runner, desktop: desktop)
        let headers = ["cookie": "__Host-obox=" + (try pairBrowser(session))]
        let state = Request(method: "GET", path: "/api/state", headers: headers, body: Data())
        let chat = Request(method: "POST", path: "/api/chat", headers: headers,
                           body: try JSONEncoder().encode(["text": "private prompt"]))
        func fetch(_ request: Request) throws -> Response {
            var reply: Response?
            session.handle(request) { reply = $0 }
            return try XCTUnwrap(reply)
        }
        session.panelVisible = { true }
        XCTAssertEqual(try fetch(chat).status, 200)
        XCTAssertTrue(runner.running)
        XCTAssertTrue(try String(decoding: fetch(state).data, as: UTF8.self).contains("private prompt"))
        session.panelVisible = { false }
        let visible = try fetch(state)
        XCTAssertEqual(visible.status, 200)
        XCTAssertTrue(String(decoding: visible.data, as: UTF8.self).contains("private prompt"))
        XCTAssertEqual(try fetch(chat).status, 200)
        XCTAssertEqual(runner.queued.count, 1)
        desktop.locked = true
        XCTAssertEqual(try fetch(state).status, 401)
        XCTAssertTrue(runner.queued.isEmpty)
        waitForTask()
        XCTAssertTrue(runner.messages.isEmpty)
        desktop.locked = false
        session.panelVisible = { false }
        XCTAssertEqual(try fetch(state).status, 401)
    }

    func testBundledAgentsWithoutShellPath() throws {
        for (directory, name) in [
            ("Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS", "codex"),
            ("Library/Application Support/Claude/claude-code/2.1.0/build/claude.app/Contents/MacOS", "claude")
        ] {
            bin = root.appendingPathComponent(directory)
            try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
            try install(name, "exit 0")
        }
        let paths = AgentRunner.bundledPaths(home: root.path).filter { $0.hasPrefix(root.path) }
        XCTAssertEqual(AgentRunner(workspace: folder, searchPaths: paths).available, ["codex", "claude"])
    }

    func testDefaultAgentForBrowserAndTasks() throws {
        XCTAssertEqual(runner.mode, .codex)
        XCTAssertNil(AgentMode.desktop.defaultAgent)
        XCTAssertEqual(AgentMode.ollama("local").defaultAgent, "codex")
        try install("codex", #"echo '{"type":"item.completed","item":{"type":"agent_message","text":"ok"}}'"#)
        try install("claude", #"echo '{"type":"result","is_error":false,"result":"ok"}'"#)
        for (mode, agent) in [(AgentMode.codex, "codex"), (.claude, "claude")] {
            runner = AgentRunner(workspace: folder, searchPaths: [bin.path], mode: mode)
            let session = Session(runner: runner, desktop: FakeDesktop())
            let headers = ["cookie": "__Host-obox=" + (try pairBrowser(session))]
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
        runner = AgentRunner(workspace: folder, searchPaths: [bin.path], mode: .desktop)
        XCTAssertEqual(runner.available, [])
        XCTAssertThrowsError(try runner.start(agent: "codex", text: "no"))
        XCTAssertThrowsError(try runner.start(agent: "claude", text: "no"))
        let model = "local:4b"
        runner = AgentRunner(workspace: folder, searchPaths: [bin.path], mode: .ollama(model))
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
