import AppKit

/// Only the paired, control-enabled agent can ask the Driver to open an
/// installed application, a web link or a document in a specific viewer.
enum MacLaunch: Equatable {
    case app(String)
    case web(URL)
    case preview(URL)

    static func previewURL(_ path: String?) -> URL? {
        guard let path, path.hasPrefix("/"), !path.hasPrefix("//"), path.utf8.count <= 4096,
              path.rangeOfCharacter(from: .controlCharacters) == nil else { return nil }
        let file = URL(fileURLWithPath: path, isDirectory: false).standardizedFileURL.resolvingSymlinksInPath()
        let supported = ["pdf", "jpg", "jpeg", "png", "heic", "heif", "gif", "tif", "tiff", "webp", "bmp"]
        guard supported.contains(file.pathExtension.lowercased()),
              (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
              FileManager.default.isReadableFile(atPath: file.path) else { return nil }
        return file
    }

    init?(_ input: DesktopInput) {
        switch input.type {
        case "open_app":
            guard let text = input.text, !text.isEmpty,
                  text.rangeOfCharacter(from: .controlCharacters) == nil,
                  text.utf8.count <= 128, !text.contains("/"), !text.contains(":"),
                  text != ".", text != "..", text == text.trimmingCharacters(in: .whitespaces) else { return nil }
            self = .app(text)
        case "open_website":
            guard let url = DesktopTools.website(input.url) else { return nil }
            self = .web(url)
        case "show_file":
            guard let file = Self.previewURL(input.path) else { return nil }
            self = .preview(file)
        default: return nil
        }
    }

    var applicationURL: URL? {
        let workspace = NSWorkspace.shared
        let name: String
        switch self {
        case .app(let value): name = value
        case .web: name = "Google Chrome"
        case .preview: return workspace.urlForApplication(withBundleIdentifier: "com.apple.Preview")
        }
        switch name.lowercased() {
        case "chrome", "google chrome": return workspace.urlForApplication(withBundleIdentifier: "com.google.Chrome")
        case "finder": return workspace.urlForApplication(withBundleIdentifier: "com.apple.finder")
        default: break
        }
        if let running = workspace.runningApplications.first(where: {
            $0.activationPolicy == .regular && $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame
        }) { return running.bundleURL }
        let roots = ["/Applications", "/System/Applications", "/System/Applications/Utilities",
                     "/Applications/Utilities", FileManager.default.homeDirectoryForCurrentUser.path + "/Applications"]
        for root in roots {
            let candidate = URL(fileURLWithPath: root, isDirectory: true)
                .appendingPathComponent(name).appendingPathExtension("app")
            guard let bundle = Bundle(url: candidate), bundle.executableURL != nil,
                  bundle.bundleIdentifier != "dev.obox.driver" else { continue }
            return candidate
        }
        return nil
    }

    func open(completion: @escaping (Bool) -> Void) {
        guard let url = applicationURL else { completion(false); return }
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        let finished: (NSRunningApplication?, Error?) -> Void = { app, error in
            DispatchQueue.main.async { completion(app != nil && error == nil) }
        }
        switch self {
        case .app:
            NSWorkspace.shared.openApplication(at: url, configuration: config, completionHandler: finished)
        case .web(let link), .preview(let link):
            NSWorkspace.shared.open([link], withApplicationAt: url, configuration: config, completionHandler: finished)
        }
    }
}
