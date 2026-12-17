import Foundation

enum MacReply {
    // Keep local filenames out of the phone's reply. An empty path signals
    // embedded or multiple links, which must never be opened automatically.
    static func localPath(in reply: String) -> String? {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "`"))
        let link = #"^!?\[[^\]\r\n]*\]\((/[^)\r\n]+|file:///[^\r\n)]+)\)$"#
        var path = text
        if let range = text.range(of: link, options: .regularExpression) {
            path = String(text[range]).replacingOccurrences(of: link, with: "$1", options: .regularExpression)
        } else if text.range(of: #"\]\((?:/|file:///)|(?:^|\s|[('"])/(?:Users|private|Volumes|tmp)/|file:///"#,
                             options: .regularExpression) == nil {
            return nil
        } else if !text.hasPrefix("/") && !text.hasPrefix("file:///") {
            return ""
        }
        if path.hasPrefix("file:///") { return URL(string: path)?.path ?? "" }
        return path.removingPercentEncoding ?? path
    }

    static func requestedPreview(_ path: String, prompt: String, workspace: URL, session: String?) -> URL? {
        let intent = #"(?i)^\s*(?:please\s+)?(?:(?:can|could|would)\s+you\s+)?(?:show|open|display|preview|create|make|generate|draw|design)\b"#
        guard prompt.range(of: intent, options: .regularExpression) != nil,
              path.hasPrefix("/"), !path.hasPrefix("//"), path.utf8.count <= 4096 else { return nil }
        var roots = [workspace]
        if let session, UUID(uuidString: session) != nil {
            let home = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath: $0) }
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
            roots.append(home.appendingPathComponent("generated_images").appendingPathComponent(session))
        }
        let candidate = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL
        for root in roots {
            let resolved = root.standardizedFileURL.resolvingSymlinksInPath().path + "/"
            guard candidate.path.hasPrefix(root.standardizedFileURL.path + "/") || candidate.path.hasPrefix(resolved),
                  let file = MacLaunch.previewURL(path), file.path.hasPrefix(resolved) else { continue }
            return file
        }
        return nil
    }
}
